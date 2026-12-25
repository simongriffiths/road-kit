# Specification Patch 20: Passkey Sign-in

**Applies to:** the `ords_local_jwt_scaffold` profile (`spec/authentication-spec-v1.md` section 11),
the sign-in page and account menu of `hello_world`, and the contract.
**Status:** draft for Simon to read, 25 December 2026. Not agreed, and nothing is built.
**Based on:** the road-auth spike, `../road-auth/docs/RESULTS.md`. An Oracle database checked a real
passkey from an iPhone, in PL/SQL.

## 1. Purpose

A person can sign in to a road-kit app with a passkey instead of a password. Each app holds its own
passkeys and issues its own tokens, as it does today. Signing in once for several apps is left for
later (Simon, 25 December 2026).

## 2. What the person sees

- **Sign-in page:** a "Sign in with a passkey" button above the user name and password. No user name
  is needed, because the passkey identifies the person.
- **My passkeys**, in the account menu: a list with a name, the date added and the date last used.
  The person can add a passkey, or remove one.
- **Remove my password**, on the same page, once the person has at least one passkey. After that,
  only a passkey signs them in.

**First passkey:** the person signs in with a password, as now, and adds a passkey.

**Lost device:** the person signs in with another passkey or their password, and removes the lost
one. If they have neither, an administrator sets a new password with
`bin/set-principal-password.sh`. No email and no recovery codes are needed.

## 3. How it works

1. The app asks the database for a random value (the challenge). It lasts 5 minutes and works once.
2. The browser asks the device to sign it, and the person approves with face, fingerprint or PIN.
3. The database checks the challenge, the web address, the passkey domain, that the device verified
   the person, and the signature. It also checks that the person is `ACTIVE`.
4. The database issues the same token that a password sign-in gives. Permissions, session context and
   the rest of the app do not change.

The passkey checks go in a new package, `passkey_api`. It returns the person's identity and does not
issue tokens. `jwt_scaffold_auth_api` still issues every token. A shared sign-in service could
therefore reuse the package later.

## 4. What is added

**Tables**

| Table | One row is |
|---|---|
| `passkey_credentials` | One passkey: its id, public key, owner, name, and dates added and last used |
| `passkey_challenges` | One challenge: its value, purpose, owner (when adding a passkey), and when it expires |

**Settings**, in `road_config`, set per environment

| Setting | Meaning |
|---|---|
| `passkey.domain` | The domain that passkeys are created for (the WebAuthn relying party ID) |
| `passkey.origins` | The exact web addresses that may use them |

If `passkey.domain` is not set, the app does not show passkeys and works as it does today. The domain
must be right before real people add passkeys, because changing it means that everyone adds new ones.
For apps under `simongriffiths.io`, the proposed value is `simongriffiths.io`.

**Routes**

| Route | Access |
|---|---|
| Get a sign-in challenge; sign in with a passkey | Public |
| Get a challenge to add a passkey; list, add and remove passkeys; remove the password | Signed-in people, through a new permission that agent roles do not hold |

## 5. Rules

- A refused sign-in gives the same 401 whatever the reason. The reason is recorded in the database.
- A person sees and removes only their own passkeys.
- The last passkey cannot be removed if the person has no password.
- Removing a passkey or a password sets `road_principals.credentials_changed_at`. road-docs uses that
  date to sign out remembered devices.
- Only ES256 passkeys are accepted, the type the spike tested. Some older Windows computers may offer
  only RS256, and cannot be used.

## 6. Tests

- The browser tests use a software passkey, as in the spike: add, sign in, remove, and remove the
  password.
- Refusals: an altered signature, a wrong challenge, a used challenge, a web address that is not
  allowed, a suspended person, and an agent that tries to add a passkey.
- The existing password, agent and endpoint tests still pass.
- Simon signs in to `hello_world` on RoadkitDB with his iPhone and his Mac.

## 7. Not included

Signing in once for several apps, email, recovery codes, letting people register themselves, and an
administrator page for other people's passkeys.

This patch does not change the profile's label of "development only". That needs the security review
that road-docs already plans before it goes live.

## 8. Adoption by road-docs

This comes after both blogs are live (planned for 3 January 2027), as a separate piece of work.
road-docs signs people in through its own `docs_device_api`, which remembers devices. That package
would need a passkey route as well as its password route.

## 9. For Simon to decide

1. **Keep the password as the way to add a first passkey and to recover?** Recommended, because it
   needs nothing new. The alternative is a one-time link made by an administrator, so that nobody
   ever needs a password. It adds a table, a route and a page.
2. **Let a person remove their password?** Recommended. While a password still works, it can still be
   guessed or given to a false site, so a passkey adds convenience but little security.
