// SPDX-License-Identifier: AGPL-3.0-only
import { installerFetch } from './agy-core.mjs'
try { await installerFetch(process.argv.slice(2)) } catch { process.exitCode = 1 }
