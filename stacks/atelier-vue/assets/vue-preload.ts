// Lets `bun test` import a `.vue` file and mount it: bunfig.toml preloads this file.
import { compileScript, parse } from '@vue/compiler-sfc';
import { GlobalRegistrator } from '@happy-dom/global-registrator';
import { plugin } from 'bun';

GlobalRegistrator.register();

await plugin({
  name: 'vue-sfc',
  setup: (build): void => {
    build.onLoad({ filter: /\.vue$/ }, async ({ path }) => {
      const { descriptor, errors } = parse(await Bun.file(path).text(), { filename: path });
      const [first] = errors;
      if (first) throw new Error(`${path}: ${first.message}`);
      // inlineTemplate puts the render function in the script; styles are not needed to test behaviour
      return { contents: compileScript(descriptor, { id: Bun.hash(path).toString(36), inlineTemplate: true }).content, loader: 'ts' };
    });
  },
});
