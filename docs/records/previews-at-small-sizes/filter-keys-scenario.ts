// The scenario profile-filter-keys.sh plays: opens <folder> maximized, waits 7 s for its previews, then types `i` and
// erases it 14 times, 0.7 s apart.
//
//   bun filter-keys-scenario.ts <file> <folder>
import { writeFileSync } from "node:fs";

const [file, folder] = process.argv.slice(2);
const steps: object[] = [{ step: "open", path: folder }, { step: "maximize" }, { step: "wait", ms: 7000 }];
for (let i = 0; i < 14; i++) {
  steps.push({ step: "type", text: "i" }, { step: "wait", ms: 700 });
  steps.push({ step: "key", key: "Backspace", modifiers: [] }, { step: "wait", ms: 700 });
}
writeFileSync(file, JSON.stringify({ name: "filter-keys", steps }, null, 1) + "\n");
