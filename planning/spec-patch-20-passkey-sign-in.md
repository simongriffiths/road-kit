# Specification Patch 20: Passkey Sign-in

**Applies to:** the `ords_local_jwt_scaffold` profile (`spec/authentication-spec-v1.md` section 11),
the sign-in page and account menu of `hello_world`, and the contract.
**Status:** agreed by Simon, 25 December 2026. Part 1 of section 9 (passkeys and script-made links) is
built. Part 2 (email) is built, with its page, and sends real email from `ROAD_KIT_DEV`.
**Based on:** the road-auth spike, `../road-auth/docs/RESULTS.md`. An Oracle database checked a real
passkey from an iPhone, in PL/SQL.

## 1. Purpose

A person signs in to a road-kit app with a passkey. They set up their first passkey, and recover from
a lost device, through a link sent to their email address (Simon, 25 December 2026). Nobody needs a
password. Each app holds its own passkeys and issues its own tokens, as it does today. Signing in once
for several apps is left for later (Simon, 25 December 2026).

## 2. What the person sees

- **Sign-in page:** a "Sign in with a passkey" button. No user name is needed, because the passkey
  identifies the person.
- **"Set up or recover your account"**, below the button. The person types their email address and gets
  a link. The page gives the same answer whether or not the address is known.
- **The link** opens a page with one button, "Create a passkey". Pressing it creates the passkey and
  signs the person in.
- **My passkeys**, in the account menu: a list with a name, the date added and the date last used.
  The person can add a passkey, or remove one. After losing a device, they remove its passkey here.

Setup and recovery are the same steps. An administrator adds the person, with their email address,
before the person can ask for a link. People cannot register themselves.

## 3. How it works

**Signing in**

1. The app asks the database for a random value (the challenge). It lasts 5 minutes and works once.
2. The browser asks the device to sign it, and the person approves with face, fingerprint or PIN.
3. The database checks the challenge, the web address, the passkey domain, that the device verified
   the person, and the signature. It also checks that the person is `ACTIVE`.
4. The database issues the same token that a password sign-in gives. Permissions, session context and
   the rest of the app do not change.

**The email link**

1. The database makes a random value for the link and stores only its hash.
2. The link lasts 1 hour, works once, and allows only one thing: adding a passkey for that person.
   Opening the page does not use it up, because some mail systems open links to check them.
3. A person can be sent 3 links an hour and 5 in 24 hours. Links may use 80% of the day's emails.
4. The person gets a second email whenever a passkey is added, so they notice one they did not add.

**Sending email:** road-blogger already has PL/SQL that sends through OCI Email Delivery
(`sub_email`, and its queue pattern `transactional-email-queue`). road-kit takes the sending and queue
parts from it, without the newsletter. OCI's free limit is 100 emails a day.

The passkey checks go in a new package, `passkey_api`. It returns the person's identity and does not
issue tokens. `jwt_scaffold_auth_api` still issues every token. A shared sign-in service could
therefore reuse the package later.

## 4. What is added

**Tables**

| Table | One row is |
|---|---|
| `passkey_credentials` | One passkey: its id, public key, owner, name, and dates added and last used |
| `passkey_challenges` | One challenge: its value, purpose, owner (when adding a passkey), and when it expires |
| `signin_links` | One email link: the hash of its value, the person, and when it expires and was used |
| `email_queue` | One email to send, with its state and next attempt |

**Settings**, in `road_config`, set per environment

| Setting | Meaning |
|---|---|
| `passkey.domain` | The domain that passkeys are created for (the WebAuthn relying party ID) |
| `passkey.origins` | The exact web addresses that may use them |
| `signin.password` | Whether password sign-in works. Off wherever real people sign in. On for development, where the tests use it |
| `email.*` | The mail server, the sender's address and name, the name of the stored credential, the setup page's address, and a daily limit |

If `passkey.domain` is not set, the app does not show passkeys and works as it does today. The domain
must be right before real people add passkeys, because changing it means that everyone adds new ones.
For apps under `simongriffiths.io`, the proposed value is `simongriffiths.io`.

**Routes**

| Route | Access |
|---|---|
| Get a sign-in challenge; sign in with a passkey | Public |
| Ask for an email link; use a link to add a passkey | Public |
| List, add and remove passkeys | Signed-in people, through a new permission that agent roles do not hold |

**Scripts**

- One script adds a person with their email address. Today nothing sets `road_principals.email`.
- One script makes a link and prints it in the terminal, without sending an email. An administrator
  uses it for the first account, and if email is not working.

## 5. Rules

- A refused sign-in gives the same 401 whatever the reason. The reason is recorded in the database.
- An email address belongs to one active person only, ignoring upper and lower case.
- A person sees and removes only their own passkeys. They can remove the last one, and use an email
  link to add another.
- Removing a passkey sets `road_principals.credentials_changed_at`. road-docs uses that date to sign
  out remembered devices.
- Only ES256 passkeys are accepted, the type the spike tested. Some older Windows computers may offer
  only RS256, and cannot be used.

**What email recovery means for security:** anyone who can read a person's email can get into their
account. The account is therefore as safe as the mailbox. This is normal for sites with email recovery.

## 6. Tests

- The browser tests use a software passkey, as in the spike: set up from a link, sign in, add and
  remove.
- Refused: an altered signature, a wrong challenge, a used challenge, a web address that is not
  allowed, a suspended person, an expired link, a used link, and an agent that tries to add a passkey.
- The existing password, agent and endpoint tests still pass.
- Simon receives a real email, sets up a passkey on his iPhone, and signs in to `hello_world` on
  RoadkitDB. He then does the same on his Mac.

## 7. Not included

Signing in once for several apps, letting people register themselves, letting people change their own
email address, recovery codes, and an administrator page for other people's passkeys.

This patch does not change the profile's label of "development only". That needs the security review
that road-docs already plans before it goes live.

## 8. Adoption by road-docs

This comes after both blogs are live (planned for 3 January 2027), as a separate piece of work.
road-docs signs people in through its own `docs_device_api`, which remembers devices. That package
would need a passkey route as well as its password route.

## 9. Order of work

1. Passkeys and links, using the script that prints the link. This needs no email.
2. Email, sent with `UTL_SMTP` through OCI Email Delivery, as road-blogger does.

**Sender:** `signin@simongriffiths.io` for every app (Simon, 25 December 2026).

**What exists already**, checked on 25 December 2026: the tenancy `simonjgriffiths`, region UK West
(`uk-cardiff-1`), root compartment, has four approved senders and one active SMTP credential,
made on 1 and 2 June 2026. On 2 June, road-blogger's queue on QuorateDB recorded an email as sent.
Nothing has been sent since as part of this work.

**Done on 25 December 2026:** `signin@simongriffiths.io` is an approved sender. The email domain
`simongriffiths.io` and its DKIM key `road-cwl-202612` exist in OCI. Simon added the DKIM
record and added OCI to the SPF record, and OCI shows the key as active.
A DMARC record (`p=none`) was added too. `ROAD_KIT_DEV` has `CREATE JOB`, network access to the mail
server, and the SMTP credential. `EXECUTE` on `DBMS_CLOUD` was given to save the credential and then taken
back. The mail server accepted a test email after that.

**What is needed from Simon**

- The test in section 6: receive a setup link, and use it on his iPhone and his Mac. The first emails
  arrived in the junk folders of Gmail and iCloud, although SPF, DKIM and DMARC passed at iCloud.
