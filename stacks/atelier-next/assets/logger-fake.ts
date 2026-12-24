// src/test-helpers/logger-fake.ts: records what it receives, so a test reads the log
import type { Logger, LogMeta } from '../use-cases/ports/logger.ts';

export type LogCall = { readonly level: 'info' | 'warn' | 'error'; readonly event: string; readonly meta?: LogMeta };
export type LoggerFake = Logger & { readonly calls: readonly LogCall[] };

export const createLoggerFake = (): LoggerFake => {
  const calls: LogCall[] = [];
  return {
    calls,
    info: (event, meta) => {
      calls.push({ level: 'info', event, meta });
    },
    warn: (event, meta) => {
      calls.push({ level: 'warn', event, meta });
    },
    error: (event, meta) => {
      calls.push({ level: 'error', event, meta });
    },
  };
};
