import type { JulGameSdlApi } from "../../../../src/platform/sdl-wasm/SDLBridge";
import { scheduleImageFetch } from "../../../../src/engine/runtime/memfsImage";
import { chargeMainThreadBudget, mainThreadBudgetAvailable } from "../../../../src/engine/runtime/mainThreadBudget";
import { normalizeAssetPath } from "../../../../src/engine/runtime/projectConfig";
import type { UiProfiledElement } from "../../../../src/engine/runtime/uiDrawProfile";
import { UI_align_to_anchor } from "./UIElement";
import { parseJuliaUiColor, type JulGameUiElement } from "./uiTypes";

export type UiImageElement = JulGameUiElement & {
    type: "UIImage";
    path: string;
    rotation: number;
    isFlipped: boolean;
    texture: number | null;
    forceClickCheck?: boolean;
    /** Set by `gfx_filter_health_bar`: only `percent` of the image is drawn, emptied from `direction`'s end. */
    fillCrop?: { percent: number; direction: string } | null;
    /** Source rect in texture pixels. Julia `UIImage.crop` (x, y, z=width, t=height). */
    sourceCrop?: { x: number; y: number; w: number; h: number } | null;
};

const imageTextures = new Map<string, number>();

export function evictUiImageTextureForPath(api: JulGameSdlApi, imagePath: string): void {
    if (!imagePath) {
        return;
    }
    const tex = imageTextures.get(imagePath);
    if (!tex) {
        return;
    }
    api.glue_SDL_DestroyTexture?.(tex);
    imageTextures.delete(imagePath);
}

export function hydrateUiImageFromJson(json: Record<string, unknown>): UiImageElement {
    return {
        type: "UIImage",
        id: (json.id as string | number) ?? 0,
        name: String(json.name ?? "Image"),
        path: normalizeAssetPath(String(json.path ?? "")),
        position: (json.position as { x: number; y: number }) ?? { x: 0, y: 0 },
        size: (json.size as { x: number; y: number }) ?? { x: 0, y: 0 },
        originalSize: (json.originalSize as { x: number; y: number }) ?? (json.size as { x: number; y: number }) ?? { x: 0, y: 0 },
        layer: typeof json.layer === "number" ? json.layer : 0,
        isActive: json.isActive !== false,
        isFlipped: !!json.isFlipped,
        rotation: typeof json.rotation === "number" ? json.rotation : 0,
        color: parseJuliaUiColor(json.color, typeof json.alpha === "number" ? json.alpha : 255),
        persistentBetweenScenes: !!json.persistentBetweenScenes,
        isWorldEntity: json.isWorldEntity === true,
        anchor: { current_state: String(json.anchor ?? "none") },
        anchorOffset: (json.anchorOffset as { x: number; y: number }) ?? { x: 0, y: 0 },
        parent: json.parent ?? null,
        clickEvents: [],
        hoverEnterEvents: [],
        hoverExitEvents: [],
        texture: null,
        forceClickCheck: !!json.forceClickCheck,
        sourceCrop: sourceCropFromJson(json.crop),
    };
}

function sourceCropFromJson(raw: unknown): { x: number; y: number; w: number; h: number } | null {
    if (raw == null || typeof raw !== "object") {
        return null;
    }
    const c = raw as { x?: number; y?: number; z?: number; t?: number; w?: number; h?: number };
    const x = c.x ?? 0;
    const y = c.y ?? 0;
    const w = c.w ?? c.z ?? 0;
    const h = c.h ?? c.t ?? 0;
    if (w <= 0 || h <= 0) {
        return null;
    }
    return { x, y, w, h };
}

export function loadUiTextureFromPath(api: JulGameSdlApi, imagePath: string): number | null {
    if (!imagePath) {
        return null;
    }
    const cached = imageTextures.get(imagePath);
    if (cached) {
        return cached;
    }
    const fullPath = "/game/assets/images/" + imagePath;
    if (!mainThreadBudgetAvailable()) {
        return null;
    }
    const decodeStarted = performance.now();
    let surface = api.glue_IMG_Load(fullPath);
    chargeMainThreadBudget(performance.now() - decodeStarted);
    if (!surface) {
        scheduleImageFetch(imagePath);
        surface = api.glue_IMG_Load(fullPath);
    }
    if (!surface) {
        // Don't leave a stale "Couldn't open …" on the SDL error queue —
        // later RenderCopyEx failures would misreport this path.
        api.glue_SDL_ClearError?.();
        return null;
    }
    const uploadStarted = performance.now();
    const tex = api.glue_SDL_CreateTextureFromSurface(0, surface);
    chargeMainThreadBudget(performance.now() - uploadStarted);
    api.glue_SDL_FreeSurface(surface);
    if (!tex) {
        console.warn("UIImage: CreateTextureFromSurface failed for " + fullPath, api.glue_SDL_GetError?.());
        return null;
    }
    imageTextures.set(imagePath, tex);
    return tex;
}

function isUiImageTextureCurrent(self: UiImageElement): boolean {
    return isUiTextureHandleCurrent(self.path, self.texture);
}

export function isUiTextureHandleCurrent(imagePath: string, texture: number | null): boolean {
    if (!imagePath || !texture) {
        return false;
    }
    return imageTextures.get(imagePath) === texture;
}

export function UI_initialize_UIImage(api: JulGameSdlApi, self: UiImageElement): void {
    if (!self.path) {
        return;
    }
    self.texture = loadUiTextureFromPath(api, self.path);
    if (self.size.x === 0 && self.size.y === 0 && self.texture) {
        const w = api.glue_texture_w?.(self.texture) ?? 0;
        const h = api.glue_texture_h?.(self.texture) ?? 0;
        if (w > 0 && h > 0) {
            self.size = { x: w, y: h };
            self.originalSize = { x: w, y: h };
        }
    }
}

function uiImageDebug(...args: unknown[]): void {
    if ((globalThis as { __JULGAME_DEBUG_UI_IMAGE?: boolean }).__JULGAME_DEBUG_UI_IMAGE) {
        console.log("[UIImage]", ...args);
    }
}

export function UI_render_UIImage(api: JulGameSdlApi, self: UiImageElement): void {
    const t0 = performance.now();
    const steps: Record<string, number> = {};
    const step = <T>(label: string, fn: () => T): T => {
        const s0 = performance.now();
        const result = fn();
        steps[label] = (steps[label] ?? 0) + (performance.now() - s0);
        return result;
    };
    const stashProfile = (bail?: string) => {
        (self as UiImageElement & UiProfiledElement).__uiProfileSteps = steps;
        uiImageDebug(self.name, bail ?? "ok", { path: self.path, texture: self.texture, steps });
    };
    if (!self.isActive || (globalThis as any).JulGame.IS_CHANGING_SCENE) {
        stashProfile("bail:inactive");
        return;
    }
    step("init", () => {
        if (!isUiImageTextureCurrent(self) && self.path) {
            self.texture = null;
            UI_initialize_UIImage(api, self);
        }
    });
    const texture = self.texture;
    if (!texture) {
        stashProfile("bail:noTexture");
        return;
    }
    if (!self.isWorldEntity) {
        step("align", () => UI_align_to_anchor(self));
    }
    step("colorMod", () => {
        const packed = api.glue_SDL_GetTextureColorMod_packed?.(texture);
        if (packed !== undefined) {
            const r = packed & 0xff;
            const g = (packed >> 8) & 0xff;
            const b = (packed >> 16) & 0xff;
            const a = (packed >> 24) & 0xff;
            if (r === self.color[0] && g === self.color[1] && b === self.color[2] && a === self.color[3]) {
                return;
            }
        }
        api.glue_SDL_SetTextureColorMod?.(texture, self.color[0], self.color[1], self.color[2]);
        api.glue_SDL_SetTextureAlphaMod?.(texture, self.color[3]);
    });
    const renderCopy = api.glue_render_copy_ex;
    if (typeof renderCopy !== "function") {
        stashProfile("bail:noRenderCopy");
        return;
    }
    const x = Math.round(self.position.x);
    const y = Math.round(self.position.y);
    const w = Math.round(self.size.x);
    const h = Math.round(self.size.y);
    const flip = self.isFlipped ? 1 : 0;
    step("renderCopy", () => {
        const src = self.sourceCrop;
        const texScale = Number((globalThis as any).JulGame?.WEB_TEXTURE_SCALE ?? 1) || 1;
        if (src != null && src.w > 0 && src.h > 0) {
            renderCopy(
                texture, 1,
                Math.floor(src.x * texScale), Math.floor(src.y * texScale),
                Math.max(1, Math.floor(src.w * texScale)), Math.max(1, Math.floor(src.h * texScale)),
                x, y, w, h, 0, 0, 0, flip,
            );
        } else if (self.fillCrop != null) {
            renderFillCropped(api, texture, self.fillCrop, x, y, w, h, flip);
        } else {
            renderCopy(texture, 0, 0, 0, 0, 0, x, y, w, h, 0, 0, 0, flip);
        }
    });
    stashProfile();
}

/** Mirrors ImageFX.jl `_gfx_filter_health_bar`: "RightToLeft" empties columns from the right, etc. */
function renderFillCropped(
    api: JulGameSdlApi,
    texture: number,
    crop: { percent: number; direction: string },
    x: number,
    y: number,
    w: number,
    h: number,
    flip: number,
): void {
    const tw = api.glue_texture_w?.(texture) ?? 0;
    const th = api.glue_texture_h?.(texture) ?? 0;
    if (tw <= 0 || th <= 0) {
        return;
    }
    const pct = Math.min(1, Math.max(0, crop.percent));
    const horizontal = crop.direction === "LeftToRight" || crop.direction === "RightToLeft";
    const srcLen = horizontal ? tw : th;
    const empty = Math.round(srcLen * (1 - pct));
    const visible = srcLen - empty;
    if (visible <= 0) {
        return;
    }
    const emptyAtStart = crop.direction === "LeftToRight" || crop.direction === "TopToBottom";
    const srcStart = emptyAtStart ? empty : 0;
    const dstLen = horizontal ? w : h;
    const dstStart = Math.round((srcStart / srcLen) * dstLen);
    const dstVisible = Math.round((visible / srcLen) * dstLen);
    if (horizontal) {
        api.glue_render_copy_ex(texture, 1, srcStart, 0, visible, th, x + dstStart, y, dstVisible, h, 0, 0, 0, flip);
    } else {
        api.glue_render_copy_ex(texture, 1, 0, srcStart, tw, visible, x, y + dstStart, w, dstVisible, 0, 0, 0, flip);
    }
}

export function clearUiImageTextureCache(api: JulGameSdlApi): void {
    const destroy = api.glue_SDL_DestroyTexture;
    if (typeof destroy === "function") {
        for (const tex of imageTextures.values()) {
            destroy(tex);
        }
    }
    imageTextures.clear();
}
export { isUiImageTextureCurrent, uiImageDebug }
