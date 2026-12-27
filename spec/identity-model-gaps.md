# Identity Model: Known Gaps

This document lists cases that `ROAD_PRINCIPALS` and `ROAD_CTX_PKG` do not cover, and what it would
take to cover them. Read it before you build an application that has social sign-in or more than one
tenant.

`database-session-context-v1.md` describes what is built.

---

## 1. One Issuer, Several Sign-in Routes per Person

**Status:** recorded 21 August 2026. Not built.

### The gap

`ROAD_PRINCIPALS` is keyed on `(issuer, subject)`, because a subject is unique only within its issuer.
That allows for several issuers. It does not allow for one issuer that gives the same person several
subjects.

Auth0, for example, puts the sign-in route in the subject:

| Route | `sub` |
|---|---|
| Email and password | `auth0\|EXAMPLE-USER-ID` |
| Google | `google-oauth2\|EXAMPLE-USER-ID` |
| Apple | `apple\|EXAMPLE-USER-ID` |

One person who uses all three has three subjects, and so three principals. Their roles are attached
to the one they used first. When they sign in by another route, the application treats them as someone
else.

### Why matching on email is not a simple fix

An email address can change, so the table treats it as an attribute and never as the key. Linking
principals by email would make it the key at the moment of linking. An application that does this
should write the decision down, and deal with three problems:

- **Unverified addresses.** Someone could register a social account with another person's address and
  take over their permissions. The link must require `email_verified`.
- **Hidden addresses.** Apple lets people hide their address and supplies a relay address, so there
  may be no shared address to match.
- **Ambiguous matches.** The application needs a rule for an address that belongs to a principal
  already linked to a different subject. Refusing is the safe choice.

The alternative is to link the accounts at the identity provider, so that the application sees one
subject. This leaves the schema alone, but needs code at the provider.

### Effect on `auto_provision_principals`

With social sign-in, anyone who has an account with that provider can authenticate. If
`auto_provision_principals` is `Y`, each of them gets a principal and the default role. road-kit ships
with `N`, which refuses unknown subjects.

### What covering it would take

1. A written decision on whether one person is one principal across all sign-in routes.
2. If so, account linking at the provider, or a step at first sign-in that links by verified email and
   has a rule for mismatches.
3. Access tokens that carry `email` and `email_verified`, if the application does the linking. A
   standard Auth0 access token has neither, so a custom claim is needed.

---

## 2. Multi-tenancy: What an Application Has to Bring

**Status:** recorded 28 August 2026. Membership is left to the application on purpose. The items under
"What road-kit does not have" are not built.

### Membership belongs to the application

road-kit has one principal per person, and `ROAD_PRINCIPAL_ROLES` gives a principal a role with no
tenant. This was a decision. An application in which one person has different authority in several
tenants adds its own membership table.

| Layer | Object | One row per | Owner |
|---|---|---|---|
| Authentication | `ROAD_PRINCIPALS` | Person | road-kit |
| Authorisation | Tenant membership | Person and tenant | The application |

A membership must give no authority outside its own tenant.

### What road-kit does not have

1. **Row-level isolation.** road-kit has no `DBMS_RLS` policy and no tenant column. The todo demo
   limits people, and the agents they own, to one person's rows with a condition in `demo_todo_api`. An application with several
   tenants should add a policy function that returns `1=0` when no tenant is set, so that a missing
   context gives no rows.
2. **A current tenant in `ROAD_CTX_PKG`.** The context holds the principal, and has no place for the
   tenant that the person is working in.
3. **A rule about where the tenant comes from.** The application should store the person's current
   tenant in the database and read it there on every request. If the browser sends the tenant in a
   header, every handler must check it, and one missed check exposes another tenant's data.

### Signing out everywhere

`road_principals.credentials_changed_at` is meant as the cut-off for ending sessions that were issued
earlier. `bin/set-principal-password.sh` sets it when it sets a password, and `passkey_api` sets it
when a passkey is removed. Nothing in road-kit reads it, so an existing token works until it expires.
An application that needs to end every session for a person can compare the token's issue time with
this column.

Suspending or retiring a principal does take effect at once, because `ROAD_CTX_PKG` refuses a
principal that is not `ACTIVE`.

### How this relates to section 1

If one person has several principals, their memberships are attached to the one they used first, and
their other tenants seem to disappear when they sign in by another route. An application can avoid
this by offering one sign-in route. An application that needs social sign-in has to solve section 1
first.
