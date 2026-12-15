/**
 * The web package lists every file it actually uploaded. Loaders use that list
 * so a missing name, or a .wav that shipped as .ogg, never becomes a 404.
 * CrazyGames QA flags each failed request.
 */

let files: Set<string> | null = null;
let loading: Promise<void> | null = null;

export function loadShippedAssetManifest(base: string): Promise<void> {
    if (files || !base) return loading ?? Promise.resolve();
    if (loading) return loading;
    const root = base.endsWith("/") ? base : `${base}/`;
    loading = (async () => {
        try {
            const res = await fetch(new URL("assets/asset-manifest.json", root).href);
            if (!res.ok) return;
            const list = await res.json();
            if (!Array.isArray(list)) return;
            files = new Set(list.filter((entry): entry is string => typeof entry === "string"));
        } catch {
            files = null;
        }
    })();
    return loading;
}

function alternateNames(folder: "images" | "sounds", requested: string): string[] {
    const names = [requested];
    if (folder === "sounds") {
        const stem = requested.replace(/\.(wav|ogg|mp3)$/i, "");
        if (stem !== requested) {
            for (const ext of [".ogg", ".mp3", ".wav"]) {
                const name = `${stem}${ext}`;
                if (name !== requested) names.push(name);
            }
        }
        return names;
    }
    if (/\.png$/i.test(requested)) names.push(requested.replace(/\.png$/i, ".jpg"));
    else if (/\.jpg$/i.test(requested)) names.push(requested.replace(/\.jpg$/i, ".png"));
    return names;
}

/**
 * Filename to fetch under `assets/<folder>/`.
 * Before the manifest loads, this is the requested name.
 * After it loads, a missing file is null so the caller does not hit the network.
 */
export function shippedName(folder: "images" | "sounds", requested: string): string | null {
    if (!requested) return null;
    if (!files) return requested;
    for (const name of alternateNames(folder, requested)) {
        if (files.has(`${folder}/${name}`)) return name;
    }
    return null;
}
