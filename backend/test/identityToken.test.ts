import { generateKeyPairSync } from "crypto";
import jwt from "jsonwebtoken";

// The JWKS is fetched over HTTP, so axios is stubbed to serve a key set we control. That
// makes it possible to exercise the real verification path — signature, issuer, audience
// and algorithm — with a token we can legitimately sign.
jest.mock("axios");
import axios from "axios";
import { verifyIdentityToken } from "../src/services/oauth/jwks";
import { ApiError } from "../src/types";

const mockedAxios = axios as jest.Mocked<typeof axios>;

const KID = "test-signing-key";
const JWKS_URI = "https://provider.example/keys";
const ISSUER = "https://provider.example";
const AUDIENCE = "com.swisssig.app";

const { privateKey, publicKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const jwk = { ...publicKey.export({ format: "jwk" }), kid: KID, alg: "RS256", use: "sig" };

/** A second key that is never published, for forging attempts. */
const foreign = generateKeyPairSync("rsa", { modulusLength: 2048 });

function sign(claims: Record<string, unknown>, options: jwt.SignOptions = {}, key = privateKey): string {
  return jwt.sign(claims, key, { algorithm: "RS256", keyid: KID, ...options });
}

function verify(token: string, overrides: Partial<Parameters<typeof verifyIdentityToken>[0]> = {}) {
  return verifyIdentityToken({
    token,
    jwksUri: JWKS_URI,
    issuers: [ISSUER],
    audiences: [AUDIENCE],
    ...overrides,
  });
}

const validClaims = {
  iss: ISSUER,
  aud: AUDIENCE,
  sub: "000123.abcdef",
  email: "reader@example.com",
  email_verified: true,
  name: "Test Reader",
};

beforeEach(() => {
  jest.clearAllMocks();
  // Each test gets a fresh URI so the module's key cache cannot leak between them.
  mockedAxios.get.mockResolvedValue({ data: { keys: [jwk] } } as never);
});

async function expectApiError(promise: Promise<unknown>, code: string): Promise<void> {
  await expect(promise).rejects.toMatchObject({ code } satisfies Partial<ApiError>);
}

describe("verifyIdentityToken", () => {
  it("accepts a correctly signed token and returns the provider's claims", async () => {
    const result = await verify(sign(validClaims));

    expect(result).toEqual({
      sub: "000123.abcdef",
      email: "reader@example.com",
      emailVerified: true,
      name: "Test Reader",
      picture: undefined,
    });
  });

  it("treats the string \"true\" as a verified email, which some providers send", async () => {
    const result = await verify(sign({ ...validClaims, email_verified: "true" }));
    expect(result.emailVerified).toBe(true);
  });

  it("rejects a token signed by a key the provider never published", async () => {
    await expectApiError(verify(sign(validClaims, {}, foreign.privateKey)), "INVALID_IDENTITY_TOKEN");
  });

  it("rejects a token minted for a different app", async () => {
    await expectApiError(verify(sign({ ...validClaims, aud: "com.someone.else" })), "INVALID_IDENTITY_TOKEN");
  });

  it("rejects a token from an unexpected issuer", async () => {
    await expectApiError(verify(sign({ ...validClaims, iss: "https://evil.example" })), "INVALID_IDENTITY_TOKEN");
  });

  it("rejects an expired token", async () => {
    const token = sign({ ...validClaims, iat: 1000, exp: 2000 });
    await expectApiError(verify(token), "INVALID_IDENTITY_TOKEN");
  });

  it("rejects an unsigned token rather than trusting its claims", async () => {
    const token = jwt.sign(validClaims, "", { algorithm: "none", keyid: KID });
    await expectApiError(verify(token), "INVALID_IDENTITY_TOKEN");
  });

  it("rejects an HMAC token, which must not be verifiable with a public key", async () => {
    const token = jwt.sign(validClaims, "shared-secret", { algorithm: "HS256", keyid: KID });
    await expectApiError(verify(token), "INVALID_IDENTITY_TOKEN");
  });

  it("rejects anything that is not a JWT", async () => {
    await expectApiError(verify("plainly-not-a-token"), "INVALID_IDENTITY_TOKEN");
  });

  it("fails closed when no audience is configured, instead of skipping the check", async () => {
    await expectApiError(verify(sign(validClaims), { audiences: [] }), "PROVIDER_NOT_CONFIGURED");
  });

  it("refetches the key set once when it sees an unfamiliar key id", async () => {
    const rotated = generateKeyPairSync("rsa", { modulusLength: 2048 });
    const rotatedJwk = { ...rotated.publicKey.export({ format: "jwk" }), kid: "rotated-key", alg: "RS256" };

    mockedAxios.get
      .mockResolvedValueOnce({ data: { keys: [jwk] } } as never)
      .mockResolvedValueOnce({ data: { keys: [jwk, rotatedJwk] } } as never);

    const token = jwt.sign(validClaims, rotated.privateKey, { algorithm: "RS256", keyid: "rotated-key" });
    const result = await verify(token, { jwksUri: "https://provider.example/rotating-keys" });

    expect(result.sub).toBe("000123.abcdef");
    expect(mockedAxios.get).toHaveBeenCalledTimes(2);
  });

  it("reports the provider as unavailable when the key set cannot be fetched", async () => {
    mockedAxios.get.mockRejectedValue(new Error("network down"));
    await expectApiError(
      verify(sign(validClaims), { jwksUri: "https://provider.example/unreachable" }),
      "IDENTITY_PROVIDER_UNAVAILABLE"
    );
  });
});
