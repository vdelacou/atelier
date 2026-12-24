// Opens every story of a built Storybook in a headless browser and fails on a fault.
//
//   bun scripts/check-stories.ts [storybook-static]
//
// Each finding starts with its tag:
//   no-story    a component file under src/components that no story shows
//   a11y        the accessibility add-on found a violation, or gave no verdict because it was turned off
//   render      the story threw, or did not finish in time
//   play        the play function threw: Storybook still calls such a story a success
//   network     the story asked for something that is not in the built Storybook
//   raw-colour  a component file holds a colour literal; colours live in src/components/tokens.css
//
// The verdict is the add-on's own, so the browser panel and this gate cannot disagree.
import path from 'node:path';
import type { BrowserContext, Page as BrowserPage } from 'playwright';
import { chromium } from 'playwright';

type Entry = { readonly id: string; readonly type: string; readonly componentPath?: string };
type Violation = { readonly id: string; readonly help: string };
type Report = { readonly type: string; readonly status: string; readonly result?: { readonly violations?: readonly Violation[] } };
type Heard = { readonly event: string; readonly payload: { readonly message?: string; readonly title?: string } | null };
// what `listen` leaves in the page
type Page = { __heard: Heard[]; __reports?: Report[] };

const COMPONENTS = 'src/components';
const TOKENS = `${COMPONENTS}/tokens.css`;
const DEADLINE_MS = 15_000;
const PARALLEL_PAGES = 4;
const TAG_OF_EVENT: Readonly<Record<string, string>> = {
  playFunctionThrewException: 'play',
  unhandledErrorsWhilePlaying: 'play',
  storyThrewException: 'render',
  storyErrored: 'render',
  storyMissing: 'render',
};
const COLOUR = /#(?:[\da-f]{3,4}|[\da-f]{6}|[\da-f]{8})\b(?![\w-])|\b(?:rgb|hsl|hwb|lab|lch|oklab|oklch)a?\(/gi;

const root = path.resolve(process.argv[2] ?? 'storybook-static');

const filesOf = async (pattern: string): Promise<readonly string[]> => {
  const files = await Array.fromAsync(new Bun.Glob(pattern).scan('.'));
  return files.map((file) => file.replaceAll('\\', '/'));
};

const entriesOf = async (): Promise<readonly Entry[]> => {
  const index: { readonly entries: Readonly<Record<string, Entry>> } = await Bun.file(path.join(root, 'index.json')).json();
  return Object.values(index.entries).filter((entry) => entry.type === 'story');
};

const unshown = async (entries: readonly Entry[]): Promise<readonly string[]> => {
  const shown = new Set(entries.map((entry) => entry.componentPath?.replace(/^\.\//, '')));
  const files = await filesOf(`${COMPONENTS}/**/*.{vue,tsx}`);
  return files.filter((file) => !/\.(?:test|stories)\.tsx$/.test(file) && !shown.has(file)).map((file) => `no-story ${file}: no story names it as its component`);
};

const coloursIn = async (file: string): Promise<readonly string[]> => {
  const source = await Bun.file(file).text();
  return Array.from(source.matchAll(COLOUR), ([colour]) => `raw-colour ${file}: ${colour}, use a token of ${TOKENS}`);
};

const rawColours = async (): Promise<readonly string[]> => {
  const files = await filesOf(`${COMPONENTS}/**/*.{vue,tsx,css}`);
  const found = await Promise.all(files.filter((file) => file !== TOKENS).map((file) => coloursIn(file)));
  return found.flat();
};

// Runs in the page before Storybook does, and keeps what its channel reports. It is sent as text,
// so it can use nothing from this module.
const listen = (events: readonly string[]): void => {
  type Channel = { readonly on: (name: string, listener: (payload: unknown) => void) => void };
  const page = globalThis as unknown as Page;
  page.__heard = [];
  let channel: Channel | undefined;
  Object.defineProperty(globalThis, '__STORYBOOK_ADDONS_CHANNEL__', {
    configurable: true,
    get: () => channel,
    set: (created: Channel) => {
      channel = created;
      for (const event of events) {
        created.on(event, (payload) => {
          page.__heard.push({ event, payload: [payload].flat()[0] as Heard['payload'] });
        });
      }
      created.on('storyFinished', (payload) => {
        page.__reports = (payload as { readonly reporters: Report[] }).reporters;
      });
    },
  });
};

const accessibility = (reports: readonly Report[]): readonly string[] => {
  const report = reports.find((candidate) => candidate.type === 'a11y');
  if (report === undefined) return ['a11y no verdict: the check is turned off for this story'];
  if (report.status === 'passed') return [];
  const violations = report.result?.violations ?? [];
  return violations.length > 0 ? violations.map((violation) => `a11y ${violation.id}: ${violation.help}`) : [`a11y verdict ${report.status}`];
};

const firstLine = ({ event, payload }: Heard): string => {
  const [line] = Bun.stripANSI(payload?.message ?? payload?.title ?? 'no message').split('\n', 1);
  return `${TAG_OF_EVENT[event]} ${line}`;
};

// Every request of the page that the built Storybook does not answer, as it happens.
const watchNetwork = async (page: BrowserPage, origin: string): Promise<ReadonlySet<string>> => {
  const asked = new Set<string>();
  await page.route(
    (url) => url.origin !== origin,
    async (route) => {
      asked.add(`network ${route.request().url()}`);
      await route.abort();
    }
  );
  page.on('response', (response) => {
    if (response.status() === 404) asked.add(`network ${new URL(response.url()).pathname}`);
  });
  page.on('websocket', (socket) => {
    asked.add(`network ${socket.url()}`);
  });
  return asked;
};

const isFinished = async (page: BrowserPage): Promise<boolean> => {
  try {
    await page.waitForFunction(() => '__reports' in globalThis, undefined, { timeout: DEADLINE_MS });
    return true;
  } catch {
    return false;
  }
};

const faultsOf = async (context: BrowserContext, origin: string, id: string): Promise<readonly string[]> => {
  const page = await context.newPage();
  const asked = await watchNetwork(page, origin);
  await page.goto(`${origin}/iframe.html?viewMode=story&id=${id}`);
  const finished = await isFinished(page);
  const { heard, reports } = await page.evaluate(() => {
    const { __heard, __reports = [] } = globalThis as unknown as Page;
    return { heard: __heard, reports: __reports };
  });
  await page.close();
  const verdict = finished ? accessibility(reports) : [`render not finished after ${DEADLINE_MS} ms`];
  return [...heard.map((one) => firstLine(one)), ...verdict, ...asked].map((fault) => `${fault} (${id})`);
};

const browse = async (entries: readonly Entry[]): Promise<readonly string[]> => {
  const server = Bun.serve({
    port: 0,
    hostname: '127.0.0.1',
    fetch: async (request) => {
      const { pathname } = new URL(request.url);
      const file = Bun.file(path.join(root, decodeURIComponent(pathname)));
      return (await file.exists()) ? new Response(file) : new Response('not found', { status: 404 });
    },
  });
  const browser = await chromium.launch();
  // no motion: a colour that is still fading would be judged halfway
  const context = await browser.newContext({ reducedMotion: 'reduce' });
  await context.addInitScript(listen, Object.keys(TAG_OF_EVENT));
  const waiting = [...entries];
  const found: string[] = [];
  const work = async (): Promise<void> => {
    for (let entry = waiting.shift(); entry !== undefined; entry = waiting.shift()) {
      const faults = await faultsOf(context, server.url.origin, entry.id);
      found.push(...faults);
    }
  };
  await Promise.all(Array.from({ length: PARALLEL_PAGES }, work));
  await browser.close();
  await server.stop(true);
  return found;
};

const entries = await entriesOf();
const statics = await Promise.all([unshown(entries), rawColours()]);
const inBrowser = await browse(entries);
const findings = [...statics.flat(), ...inBrowser].toSorted((left, right) => left.localeCompare(right));
for (const finding of findings) process.stderr.write(`${finding}\n`);
process.stdout.write(`check-stories: ${entries.length} stories, ${findings.length} finding(s)\n`);
// an empty Storybook proves nothing
process.exitCode = findings.length > 0 || entries.length === 0 ? 1 : 0;
