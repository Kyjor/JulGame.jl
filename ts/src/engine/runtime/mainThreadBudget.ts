/**
 * SDL audio in this wasm build is a ScriptProcessorNode on the main thread.
 * Mix_OpenAudio queues about 180ms. A scene change that decodes every PNG and
 * sound in one turn delays that callback and the music underruns.
 * Heavy work spends from this budget and waits for the next frame once it is gone.
 * Reset on each animation frame, and after an explicit yield back to the browser.
 */

const BUDGET_MS = 10;

let spentMs = 0;

export function mainThreadBudgetAvailable(): boolean {
    return spentMs < BUDGET_MS;
}

export function chargeMainThreadBudget(elapsedMs: number): void {
    if (elapsedMs > 0) {
        spentMs += elapsedMs;
    }
}

export function resetMainThreadBudget(): void {
    spentMs = 0;
}

/** Let the audio callback run before the next memfs write. */
export function yieldMainThread(): Promise<void> {
    spentMs = 0;
    return new Promise((resolve) => {
        setTimeout(resolve, 0);
    });
}
