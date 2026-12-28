import { isApiError } from '../types/api';

// The browser side of passkeys (spec-patch-20). The API sends and takes bytes as base64url with no
// padding. The database makes every check; nothing here decides whether a passkey is good.

export interface PasskeyRequestOptions {
  challenge: string;
  domain: string;
}

export interface PasskeyCreationOptions extends PasskeyRequestOptions {
  user: { id: string; name: string; display_name: string };
  exclude: string[];
}

export type PasskeyResponse = Record<string, string | number>;

export interface Message {
  kind: 'info' | 'error';
  text: string;
}

const ES256 = -7;

function decode(text: string): Uint8Array<ArrayBuffer> {
  return Uint8Array.from(atob(text.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));
}

function encode(bytes: ArrayBuffer): string {
  const text = Array.from(new Uint8Array(bytes), (b) => String.fromCharCode(b)).join('');
  return btoa(text).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

export const passkeysSupported = () => typeof window.PublicKeyCredential === 'function' && Boolean(navigator.credentials);

// Asks the device to make a passkey. Safari allows this only soon after a click, so a caller does
// nothing between the click and this call except fetch the challenge.
export async function createPasskey(options: PasskeyCreationOptions, appName: string): Promise<PasskeyResponse> {
  const made = await navigator.credentials.create({
    publicKey: {
      challenge: decode(options.challenge),
      rp: { id: options.domain, name: appName },
      user: { id: decode(options.user.id), name: options.user.name, displayName: options.user.display_name },
      pubKeyCredParams: [{ type: 'public-key', alg: ES256 }],
      excludeCredentials: options.exclude.map((id) => ({ type: 'public-key', id: decode(id) })),
      authenticatorSelection: { residentKey: 'required', requireResidentKey: true, userVerification: 'required' },
      attestation: 'none'
    }
  }) as PublicKeyCredential;
  const response = made.response as AuthenticatorAttestationResponse;
  const publicKey = response.getPublicKey();
  if (!publicKey) throw new DOMException('No public key', 'NotSupportedError');
  return {
    credential_id: encode(made.rawId),
    client_data_json: encode(response.clientDataJSON),
    authenticator_data: encode(response.getAuthenticatorData()),
    public_key: encode(publicKey),
    public_key_algorithm: response.getPublicKeyAlgorithm()
  };
}

// Asks the device for an answer from a passkey. To sign in, no passkey is named, so the device offers
// those it holds for the domain. To confirm who is signed in, only that person's passkeys are named.
export async function askForPasskey(options: PasskeyRequestOptions & { credential_ids?: string[] }): Promise<PasskeyResponse> {
  const got = await navigator.credentials.get({
    publicKey: {
      challenge: decode(options.challenge),
      rpId: options.domain,
      userVerification: 'required',
      allowCredentials: options.credential_ids?.map((id) => ({ type: 'public-key', id: decode(id) }))
    }
  }) as PublicKeyCredential;
  const response = got.response as AuthenticatorAssertionResponse;
  return {
    credential_id: encode(got.rawId),
    client_data_json: encode(response.clientDataJSON),
    authenticator_data: encode(response.authenticatorData),
    signature: encode(response.signature)
  };
}

// What to tell the person when a step fails. The browser gives the same NotAllowedError when they
// cancel, when they take too long and when the device has no passkey, so the text covers all three.
export function passkeyProblem(e: unknown, step: 'create' | 'sign-in'): Message {
  if (isApiError(e)) {
    return {
      kind: 'error',
      text: e.error === 'invalid_passkey'
        ? step === 'create'
          ? 'The passkey was not accepted. Try again.'
          : 'The passkey was not accepted. It may have been removed from your account.'
        : e.message
    };
  }
  switch (e instanceof DOMException ? e.name : '') {
    case 'NotAllowedError':
    case 'AbortError':
      return {
        kind: 'info',
        text: step === 'create' ? 'No passkey was created. You can try again.' : 'No passkey was used. You can try again.'
      };
    case 'InvalidStateError':
      return { kind: 'info', text: 'This device already has a passkey for this account.' };
    case 'NotSupportedError':
      return { kind: 'error', text: 'This device cannot make the type of passkey this app needs. Try another device.' };
    case 'SecurityError':
      return { kind: 'error', text: 'This app cannot use passkeys at this web address. Tell your administrator.' };
    default:
      return { kind: 'error', text: 'Something went wrong. Check your connection and try again.' };
  }
}

// A first name for a new passkey. An iPad says that it is a Mac, but only an iPad has a touch screen.
export function deviceName(): string {
  const ua = navigator.userAgent;
  if (/iPhone/.test(ua)) return 'iPhone';
  if (/iPad/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1)) return 'iPad';
  if (/Android/.test(ua)) return 'Android device';
  if (/Macintosh/.test(ua)) return 'Mac';
  if (/Windows/.test(ua)) return 'Windows PC';
  return 'Passkey';
}
