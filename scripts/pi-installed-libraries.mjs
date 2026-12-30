#!/usr/bin/env node
// scripts/use-installed-pi-libraries.sh puts this file in place of the start file
// behind the `pi` command. Pi's own start file runs a prebuilt bundle with its
// libraries compiled in, which no npm override reaches. Importing the package by
// its published name runs the same program from the installed copies.
import { enableCompileCache } from "node:module";

enableCompileCache();

// The setup Pi's own unbundled cli.js does before main().
process.title = "pi";
process.env.PI_CODING_AGENT = "true";
process.env.AI_AGENT = "pi";
process.emitWarning = () => {};

// Pi does not export its HTTP setup, and main() runs it only after the `pi auth`
// commands, which would then ignore HTTP_PROXY and HTTPS_PROXY. These are the
// matching parts of that setup. They go in before Pi loads, so that Pi treats
// this fetch as Node's own and replaces it with its full setup later.
const { EnvHttpProxyAgent, install, setGlobalDispatcher } = await import("undici");
setGlobalDispatcher(
  new EnvHttpProxyAgent({
    allowH2: false,
    proxyTunnel: true,
    connect: { autoSelectFamilyAttemptTimeout: 2_000 },
  }),
);
install();

const { main } = await import("@earendil-works/pi-coding-agent");
// Not awaited, as in cli.js: Node exits 13 if the event loop empties first.
main(process.argv.slice(2));
