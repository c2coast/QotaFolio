// The updater refuses an update whose build number is not a whole number (the delegate in app/updates/sparkle/), and
// Sparkle offers only a build above the one running. The first release was build 100, so every build is above it. The build
// number is CURRENT_PROJECT_VERSION, which becomes CFBundleVersion and the appcast's sparkle:version.
//
// Both numbers stand in project-version.yml alone, which the release lane reads and project.yml includes. A number in
// project.yml would win over that file in the build, and the lane would name the release by the other one.
import { appFiles, lineAt, read, report } from "./tree.mjs";

const SPEC = "project-version.yml";
const SHIPPED = 100;

const spec = read(SPEC);
const builds = [...spec.matchAll(/CURRENT_PROJECT_VERSION:\s*"?([^"\s]*)"?/g)];
report(`a build number above ${SHIPPED}`, 1, [
  ...(builds.length ? [] : [`${SPEC}:1 sets no CURRENT_PROJECT_VERSION. Set it to a whole number above ${SHIPPED}.`]),
  ...(/MARKETING_VERSION:\s*"\d+(\.\d+)+"/.test(spec) ? [] : [`${SPEC}:1 sets no MARKETING_VERSION. Set it to the version, in quotes, such as "1.14.0".`]),
  ...builds
    .filter(([, build]) => !/^[1-9]\d*$/.test(build) || Number(build) <= SHIPPED)
    .map((m) => `${SPEC}:${lineAt(spec, m.index)} sets build ${m[1]}. The updater takes only a whole number, and the first release was build ${SHIPPED}.`),
]);

const others = appFiles.filter((path) => /^project[\w-]*\.yml$/.test(path) && path !== SPEC);
report(
  "the version in one file",
  others.length,
  others.flatMap((path) =>
    [...read(path).matchAll(/\b(MARKETING_VERSION|CURRENT_PROJECT_VERSION):/g)].map(
      (m) => `${path}:${lineAt(read(path), m.index)} sets ${m[1]}, which would win over ${SPEC} in the build and not in the release lane. Set it in ${SPEC} and take it out here.`,
    ),
  ),
);
