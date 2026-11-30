import { element, StrataError } from "./lib.ts";

const check = (what: string, ok: boolean) => {
  console.log((ok ? "ok   " : "FAIL ") + what);
  if (!ok) process.exitCode = 1;
};

check("element([4, 5], 1) is 5", element([4, 5], 1) === 5);
try {
  element([4, 5], 7);
  check("an index past the end is a fault", false);
} catch (e) {
  check("an index past the end is a fault", e instanceof StrataError && e.kind === "fault");
}
check("the module starts again after a fault", element([4, 5], 0) === 4);
