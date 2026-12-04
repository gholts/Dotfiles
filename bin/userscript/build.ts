import { $, Glob } from "bun";
import { rm } from "node:fs/promises";

const root = import.meta.dir;
const dist = `${root}/dist`;
const projects = [...new Glob("*/src/main.ts").scanSync(root)]
    .map((path) => path.split("/")[0])
    .sort();
const requested = Bun.argv.slice(2);

if (!requested.length) await rm(dist, { recursive: true, force: true });

for (const name of requested.length ? requested : projects) {
    if (!projects.includes(name))
        throw new Error(`No userscript named ${name}`);
    await $`${root}/node_modules/.bin/tsc -p ${name}`.cwd(root);
    const { HEADER } = await import(`${root}/${name}/src/meta.ts`);
    const result = await Bun.build({
        entrypoints: [`${root}/${name}/src/main.ts`],
        format: "iife",
        target: "browser",
    });
    const code = await result.outputs[0].text();
    const prologue = "(() => {\n";
    if (!code.startsWith(prologue))
        throw new Error(`Unexpected bundle prologue in ${name}`);
    await Bun.write(
        `${dist}/${name}.user.js`,
        `${HEADER}\n${prologue}  "use strict";\n${code.slice(prologue.length)}`,
    );
    console.log(`Built dist/${name}.user.js`);
}

if (!requested.length) {
    for (const path of new Glob("*/*.user.js").scanSync(root)) {
        const [name, file] = path.split("/");
        if (file !== `${name}.user.js`) continue;
        await Bun.write(`${dist}/${file}`, Bun.file(`${root}/${path}`));
    }
}
