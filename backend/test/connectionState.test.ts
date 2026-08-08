import { canonicalPair, resolveRequestTransition, RequestTransition } from "../src/services/connectionState";

type Status = "PENDING" | "ACCEPTED" | "DECLINED" | "WITHDRAWN";
const req = (status: Status) => ({ status: status as never });

describe("resolveRequestTransition", () => {
  const cases: Array<[string, Parameters<typeof resolveRequestTransition>, RequestTransition]> = [
    ["nothing between them", [null, null, false], "create"],
    ["already connected wins over everything", [req("PENDING"), req("PENDING"), true], "already_connected"],
    ["they asked first and are waiting", [null, req("PENDING"), false], "mutual_accept"],
    ["asking twice is idempotent", [req("PENDING"), null, false], "idempotent"],
    ["accepted but no connection row is reconciled", [req("ACCEPTED"), null, false], "already_connected"],
    ["they turned this sender down", [req("DECLINED"), null, false], "declined"],
    ["reopening after withdrawing", [req("WITHDRAWN"), null, false], "reopen"],
    ["the caller once declined them, now wants in", [null, req("DECLINED"), false], "create"],
    ["they withdrew theirs; caller starts fresh", [null, req("WITHDRAWN"), false], "create"],
    ["mutual beats the caller's own withdrawn row", [req("WITHDRAWN"), req("PENDING"), false], "mutual_accept"],
    ["mutual beats the caller's own declined row", [req("DECLINED"), req("PENDING"), false], "mutual_accept"],
  ];

  it.each(cases)("%s", (_name, args, expected) => {
    expect(resolveRequestTransition(...args)).toBe(expected);
  });

  it("never lets a declined sender through by going via the reverse row", () => {
    // The recipient declining must stick for this hackathon however the sender comes back,
    // unless the recipient themselves opens a request.
    expect(resolveRequestTransition(req("DECLINED"), null, false)).toBe("declined");
    expect(resolveRequestTransition(req("DECLINED"), req("DECLINED"), false)).toBe("declined");
    expect(resolveRequestTransition(req("DECLINED"), req("WITHDRAWN"), false)).toBe("declined");
  });
});

describe("canonicalPair", () => {
  it("orders a pair the same way regardless of argument order", () => {
    expect(canonicalPair("aaa", "bbb")).toEqual(canonicalPair("bbb", "aaa"));
    expect(canonicalPair("aaa", "bbb")).toEqual({ userAId: "aaa", userBId: "bbb" });
  });

  it("holds for realistic uuids in both directions", () => {
    const a = "0f8fad5b-d9cb-469f-a165-70867728950e";
    const b = "7c9e6679-7425-40de-944b-e07fc1f90ae7";
    expect(canonicalPair(a, b)).toEqual({ userAId: a, userBId: b });
    expect(canonicalPair(b, a)).toEqual({ userAId: a, userBId: b });
  });
});
