import {
    Component_load_sound,
    Component_play,
    Component_toggle_sound,
} from "../../../_generated/src/engine/Component/SoundSource";
import type { Scene } from "../../../_generated/src/engine/Scene";
import { chargeMainThreadBudget, mainThreadBudgetAvailable } from "./mainThreadBudget";

/** SDL2 `AUDIO_S16LSB` / mixer default for `Mix_OpenAudio`. */
export const MIX_DEFAULT_FORMAT = 0x8010;

type AudioApi = {
    glue_Mix_OpenAudio: (frequency: number, format: number, channels: number, chunksize: number) => number;
    glue_Mix_MasterVolume?: (volume: number) => number;
    glue_SDL_GetError?: () => string;
};

let audioOpened = false;

type PendingSound = {
    source: { path?: string; isMusic?: boolean; isPlaying?: boolean; sound?: unknown };
    path: string;
    isMusic: boolean;
    play: boolean;
};

const pendingSounds: PendingSound[] = [];

function loadSoundBudgeted(
    source: PendingSound["source"],
    path: string,
    isMusic: boolean,
    play: boolean,
): void {
    const already = pendingSounds.find((item) => item.source === source);
    if (!mainThreadBudgetAvailable()) {
        if (already) {
            already.play = already.play || play;
            return;
        }
        pendingSounds.push({ source, path, isMusic, play });
        return;
    }
    const started = performance.now();
    Component_load_sound(source as never, path, isMusic);
    chargeMainThreadBudget(performance.now() - started);
    if (play && source.sound) {
        Component_play(source as never, -1);
        source.isPlaying = true;
    }
}

/** Decode a few queued scene sounds per frame so Mix_LoadWAV does not stall music. */
export function pumpDeferredSoundLoads(): void {
    while (pendingSounds.length > 0 && mainThreadBudgetAvailable()) {
        const item = pendingSounds.shift();
        if (!item) {
            return;
        }
        const started = performance.now();
        Component_load_sound(item.source as never, item.path, item.isMusic);
        chargeMainThreadBudget(performance.now() - started);
        if (item.play && item.source.sound) {
            Component_play(item.source as never, -1);
            item.source.isPlaying = true;
        }
    }
}

export function tryOpenGameAudio(api: AudioApi): boolean {
    if (audioOpened) {
        return true;
    }
    const code = api.glue_Mix_OpenAudio(22050, MIX_DEFAULT_FORMAT, 2, 1024);
    if (code === 0) {
        audioOpened = true;
        (globalThis as unknown as { __julgameAudioOpen?: boolean }).__julgameAudioOpen = true;
        api.glue_Mix_MasterVolume?.(128);
    } else if (api.glue_SDL_GetError) {
        console.warn(`Mix_OpenAudio failed: ${api.glue_SDL_GetError()}`);
    }
    return audioOpened;
}

/** `skipPersistent`: persistent entities keep their loaded sounds across scene changes (as on desktop). */
export function reloadEntitySounds(scene: Scene, skipPersistent = false): void {
    for (const entity of scene.entities) {
        if (skipPersistent && entity.persistentBetweenScenes) {
            continue;
        }
        const ss = entity.soundSource as { path?: string; isMusic?: boolean } | null;
        if (!ss?.path) {
            continue;
        }
        loadSoundBudgeted(ss, ss.path, !!ss.isMusic, false);
    }
}

/** Start scene music entities (DJ uses `playOnStart: false`; paths come from scene JSON). */
export function playSceneMusic(scene: Scene, skipPersistent = false): void {
    for (const entity of scene.entities) {
        if (skipPersistent && entity.persistentBetweenScenes) {
            continue;
        }
        const ss = entity.soundSource as {
            path?: string;
            isMusic?: boolean;
            isPlaying?: boolean;
        } | null;
        if (!ss?.isMusic || !ss.path) {
            continue;
        }
        loadSoundBudgeted(ss, ss.path, true, true);
    }
}

/** Julia `initialize_scripts_and_components` — start `playOnStart` music/SFX after audio is open. */
export function playSoundsOnStart(scene: Scene): void {
    for (const entity of scene.entities) {
        const ss = entity.soundSource as {
            playOnStart?: boolean;
            isPlaying?: boolean;
            isMusic?: boolean;
            path?: string;
            sound?: unknown;
        } | null;
        if (!ss?.playOnStart || ss.isPlaying || !ss.path) {
            continue;
        }
        if (!ss.sound) {
            loadSoundBudgeted(ss, ss.path, !!ss.isMusic, true);
            continue;
        }
        Component_toggle_sound(ss as never);
    }
}

/** Browser audio unlock: open mixer, load sounds, start music + playOnStart SFX. */
export function unlockSceneAudio(api: AudioApi, scene: Scene): boolean {
    if (!tryOpenGameAudio(api)) {
        return false;
    }
    reloadEntitySounds(scene);
    playSceneMusic(scene);
    playSoundsOnStart(scene);
    return true;
}
