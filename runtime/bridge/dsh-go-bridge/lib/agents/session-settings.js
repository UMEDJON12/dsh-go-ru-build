// Serialized settings writes become visible only after the saved file is replaced.
import { randomUUID } from 'node:crypto';
import { mkdir, readFile, rename, rm, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';

export class SessionSettings {
  #file;
  #defaults;
  #phoneDefaults;
  #value;
  #pending = Promise.resolve();

  constructor(dataRoot, defaults, phoneDefaults = false) {
    this.#phoneDefaults = phoneDefaults;
    this.#file = join(dataRoot, 'session-settings.json');
    this.#defaults = defaults;
  }

  get pending() { return this.#pending; }

  update({ idleMinutes, maxLive, scanWsl } = {}) {
    const result = this.#pending.then(async () => {
      if (this.#value === undefined) {
        try {
          const { phoneLimitV2, ...saved } = JSON.parse(await readFile(this.#file, 'utf8'));
          // Old phones saved the default 2 even when only idle timeout changed.
          if (this.#phoneDefaults && !phoneLimitV2 && saved.maxLive === 2) saved.maxLive = this.#defaults.maxLive;
          this.#value = saved;
        }
        catch (error) {
          if (error.code !== 'ENOENT') throw error;
          this.#value = this.#defaults;
        }
      }
      const next = { ...this.#value };
      if (idleMinutes === undefined && maxLive === undefined && scanWsl === undefined) return next;
      if (idleMinutes !== undefined) next.idleMinutes = idleMinutes;
      if (maxLive !== undefined) next.maxLive = maxLive;
      if (scanWsl !== undefined) next.scanWsl = scanWsl;
      await mkdir(dirname(this.#file), { recursive: true });
      const temporary = `${this.#file}.${randomUUID()}.tmp`;
      try {
        const stored = this.#phoneDefaults ? { ...next, phoneLimitV2: true } : next;
        await writeFile(temporary, `${JSON.stringify(stored)}\n`, { mode: 0o600 });
        await rename(temporary, this.#file);
      } catch (error) {
        await rm(temporary, { force: true });
        throw error;
      }
      this.#value = next;
      return { ...next };
    });
    this.#pending = result.catch(() => {});
    return result;
  }
}
