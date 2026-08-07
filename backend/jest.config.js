/** @type {import('jest').Config} */
module.exports = {
  preset: "ts-jest",
  testEnvironment: "node",
  roots: ["<rootDir>/test"],
  testMatch: ["**/*.test.ts"],
  // The source tree is compiled with `rootDir: src`, which ts-jest would otherwise apply
  // to test files living outside it.
  transform: {
    "^.+\\.ts$": ["ts-jest", { tsconfig: { rootDir: "." } }],
  },
};
