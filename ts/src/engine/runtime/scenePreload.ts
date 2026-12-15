/**
 * While a scene is on screen, pull the next scenes' files into memory and decode
 * them a little at a time. The scene change then hits caches instead of decoding
 * on the music callback's thread.
 */

import { warm_image_surface } from "../../../_generated/src/engine/Component/Sprite";
import { load_sound_sdl } from "../../../_generated/src/engine/Component/SoundSource";
import { ensureSceneAssetsInMemfs, type SceneJson } from "./SceneBuilder";
import { mainThreadBudgetAvailable } from "./mainThreadBudget";

type EmMod = { FS?: { mkdirTree: (p: string) => void; writeFile: (p: string, data: Uint8Array) => void } };

export type ScenePreloadContext = {
    scenesBaseUrl: string;
    memfsAssetBaseUrl: string;
    emscriptenModule: EmMod;
};

const NEXT_SCENES: Record<string, string[]> = {
    title_scene: ["map.json", "unlocks.json"],
    map: ["battle.json", "event.json", "rest.json", "shop.json", "hamster-shop.json", "upgraded-shop.json"],
    battle: ["map.json"],
    event: ["map.json", "battle.json"],
    rest: ["map.json"],
    shop: ["map.json"],
    "hamster-shop": ["map.json"],
    "upgraded-shop": ["map.json"],
    unlocks: ["title_scene.json", "map.json"],
};

const SCENE_THEMES: Record<string, string[]> = {
    "title_scene.json": ["sleeperbeginnings"],
    "map.json": ["patientbravery", "patientbraverydrums"],
    "battle.json": ["chivalrousbravery", "syntheticpresent"],
    "event.json": ["patientbravery", "patientbraverydrums"],
    "rest.json": ["patientbravery"],
    "shop.json": ["shop"],
    "hamster-shop.json": ["shop"],
    "upgraded-shop.json": ["shop"],
};

type PreloadJob =
    | { kind: "scene"; file: string }
    | { kind: "image"; path: string }
    | { kind: "sound"; path: string; music: boolean };

const queue: PreloadJob[] = [];
const warmedImages = new Set<string>();
const warmedSounds = new Set<string>();
let context: ScenePreloadContext | null = null;
let loadingScene: string | null = null;

export function installScenePreload(next: ScenePreloadContext): void {
    context = next;
    const jg = (globalThis as unknown as { JulGame?: Record<string, unknown> }).JulGame;
    if (jg) {
        jg.preload_scene = prioritizeScenePreload;
    }
}

function sceneFileOf(name: string): string {
    let file = String(name ?? "").split(":")[0].trim().replace(/\\/g, "/");
    const slash = file.lastIndexOf("/");
    if (slash >= 0) {
        file = file.slice(slash + 1);
    }
    if (!file) {
        return "";
    }
    return file.endsWith(".json") ? file : `${file}.json`;
}

function sceneKey(file: string): string {
    return file.replace(/\.json$/i, "");
}

/** Start warming the scenes this one can go to. */
export function noteSceneReady(sceneName: string): void {
    const key = sceneKey(sceneFileOf(sceneName));
    for (const file of NEXT_SCENES[key] ?? []) {
        enqueueScene(file, false);
    }
}

/** Pull a scene to the front of the queue. Called when a wipe starts. */
export function prioritizeScenePreload(sceneName: string): void {
    const file = sceneFileOf(sceneName);
    if (!file) {
        return;
    }
    const idx = queue.findIndex((job) => job.kind === "scene" && job.file === file);
    if (idx > 0) {
        const [job] = queue.splice(idx, 1);
        queue.unshift(job);
        return;
    }
    if (idx === 0 || loadingScene === file) {
        return;
    }
    enqueueScene(file, true);
}

function enqueueScene(file: string, front: boolean): void {
    if (queue.some((job) => job.kind === "scene" && job.file === file) || loadingScene === file) {
        return;
    }
    const job: PreloadJob = { kind: "scene", file };
    if (front) {
        queue.unshift(job);
    } else {
        queue.push(job);
    }
}

function musicFile(theme: string): string | null {
    const getter = (globalThis as {
        JulGame?: { UserGlobals?: { Module?: { get_asset_path?: (type: string, name: string) => string } } };
    }).JulGame?.UserGlobals?.Module?.get_asset_path;
    if (!getter) {
        return `music-${theme}-0000.mp3`;
    }
    try {
        const path = getter("music", theme);
        return path || null;
    } catch {
        return null;
    }
}

function queueSound(path: string, music: boolean): void {
    const key = `${music ? "m:" : "w:"}${path}`;
    if (!path || warmedSounds.has(key) || queue.some((job) => job.kind === "sound" && job.path === path && job.music === music)) {
        return;
    }
    queue.push({ kind: "sound", path, music });
}

function queueImage(path: string): void {
    if (!path || warmedImages.has(path) || queue.some((job) => job.kind === "image" && job.path === path)) {
        return;
    }
    queue.push({ kind: "image", path });
}

function sceneSoundPaths(json: SceneJson): string[] {
    const paths: string[] = [];
    for (const ent of json.Entities ?? []) {
        for (const component of ent.components ?? []) {
            if (component.type === "SoundSource" && typeof component.path === "string" && component.path) {
                paths.push(component.path);
            }
        }
    }
    return paths;
}

async function loadScene(file: string): Promise<void> {
    const ctx = context;
    if (!ctx) {
        return;
    }
    const res = await fetch(new URL(file, ctx.scenesBaseUrl).href);
    if (!res.ok) {
        return;
    }
    const json = (await res.json()) as SceneJson;
    const images = await ensureSceneAssetsInMemfs(ctx.emscriptenModule, json, file, ctx.memfsAssetBaseUrl);
    for (const theme of SCENE_THEMES[file] ?? []) {
        const path = musicFile(theme);
        if (path) {
            queueSound(path, true);
        }
    }
    for (const path of sceneSoundPaths(json)) {
        queueSound(path, false);
    }
    for (const path of images) {
        queueImage(path);
    }
}

/** One slice per frame, and only when the frame still has main-thread time left. */
export function pumpScenePreload(): void {
    // A wipe is on screen. Decoding the next scene here is what makes that wipe stutter.
    if ((globalThis as { __nmHoldPreload?: boolean }).__nmHoldPreload) {
        return;
    }
    if (!context || !mainThreadBudgetAvailable()) {
        return;
    }
    let steps = 0;
    while (queue.length > 0 && steps < 12 && mainThreadBudgetAvailable()) {
        const job = queue[0];
        if (job.kind === "scene") {
            if (loadingScene) {
                return;
            }
            queue.shift();
            loadingScene = job.file;
            void loadScene(job.file)
                .catch((err) => {
                    console.warn(`scenePreload: ${job.file} failed`, err);
                })
                .finally(() => {
                    if (loadingScene === job.file) {
                        loadingScene = null;
                    }
                });
            return;
        }
        if (job.kind === "image") {
            const status = warm_image_surface(job.path);
            if (status === "later") {
                return;
            }
            queue.shift();
            warmedImages.add(job.path);
            steps += 1;
            continue;
        }
        if (!(globalThis as { __julgameAudioOpen?: boolean }).__julgameAudioOpen) {
            queue.push(queue.shift() as PreloadJob);
            steps += 1;
            continue;
        }
        const chunk = load_sound_sdl(job.path, job.music);
        queue.shift();
        if (typeof chunk === "number" && chunk !== 0) {
            warmedSounds.add(`${job.music ? "m:" : "w:"}${job.path}`);
        }
        steps += 1;
        return;
    }
}
