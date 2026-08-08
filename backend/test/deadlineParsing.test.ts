import { daysRemaining } from "../src/services/notifications.service";

describe("daysRemaining (server side)", () => {
  it.each([
    ["2 days left", 2], ["1 day left", 1], ["a day left", 1],
    ["about 22 hours left", 0], ["less than a minute left", 0],
    ["3 weeks left", 21], ["about 1 month left", 30],
  ])("parses %s", (input, expected) => expect(daysRemaining(input)).toBe(expected));

  it.each([
    ["Build the future of onchain finance"], ["48 hours of building"],
    ["A 36 hour hackathon for student builders"], [null], [undefined], [123],
  ])("refuses %s", (input) => expect(daysRemaining(input)).toBeNull());
});
