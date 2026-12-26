# Set up test.simongriffiths.io

These steps create a new Cloudflare Worker, `road-kit-test`, and give it the address `test.simongriffiths.io`. It passes requests from
road-kit's development app to the database. Your blogs, `write.simongriffiths.io` and their Workers are not changed.

The button names are from Cloudflare's documentation, read on 26 December 2026. If a screen looks different, stop and send a picture of it.

## Create the Worker

1. Open <https://dash.cloudflare.com/?to=/:account/workers-and-pages>. Sign in if asked.
   You should see **Workers & Pages**, with `road-docs-write` in the list.
2. Select **Create application**.
   You should see several ways to start.
3. Select **Start with Hello World!**, then **Get started**.
   You should see a box for the name and some sample code.
4. Enter the name `road-kit-test`, then select **Deploy**.
   Cloudflare should say that the Worker is deployed.

## Put the code in

5. Copy all of the code that Claude pastes into the chat. It is the file `cloudflare/test/worker.js`. On the Mac mini:
   `pbcopy < ~/Projects/road-kit/cloudflare/test/worker.js`
6. On the page of `road-kit-test`, select **Edit code**.
   You should see an editor with the sample code.
7. Delete all the sample code and paste the new code.
   The first line should start "// The Worker for https://test.simongriffiths.io". The last line should be `};`.
8. Select **Deploy**.
   Cloudflare should say that it is deployed.

## Add the address

9. Go back to the page of `road-kit-test`. Open **Settings**, then **Domains & Routes**. Select **Add**, then **Custom Domain**.
   You should see a box for the domain.
10. Enter `test.simongriffiths.io`, then select **Add Custom Domain**.
    The address should appear in the list. Cloudflare makes the DNS record and the certificate itself, which can take a few minutes.
    If it says that a record already exists, stop and tell Claude.
11. In the same list, find **workers.dev** and select **Disable**, then confirm. If **Version URLs** is on, disable it too.
    `test.simongriffiths.io` should then be the only active address.

## Check it

12. Open <https://test.simongriffiths.io>.
    The app's sign-in page should open.
13. Open <https://test.simongriffiths.io/setup>.
    The app's page for setting up a passkey should open.
14. Open <https://test.simongriffiths.io/anything>.
    You should see "Not found".
15. Tell Claude that it is done. **Do not try a passkey yet.** Passkeys work at the new address only after Claude has changed the settings.

## After Claude has changed the settings

16. Open <https://test.simongriffiths.io> and sign in with your user name and password.
    You should see the app's home page.
17. Open **My passkeys** from the account menu, and select **Add a passkey**.
    Your device should offer to save a passkey for `test.simongriffiths.io`. The list should then have the new passkey as well as the old one.
18. Sign out, then select **Sign in with a passkey**.
    You should be signed in.

The old passkey stays in the list, but it does not work at the new address. Keep it if you may want to go back to the old address.

## Undo

- **To go back to the old address:** tell Claude. The settings go back first, and then passkeys made at the old address work again.
- **To go back to earlier code:** open the Worker, then **Deployments**. Select the three dots beside the earlier version, then **Rollback**.
- **To take the address away:** open **Settings**, then **Domains & Routes**, and remove `test.simongriffiths.io` from the list. Do this only
  after the settings have gone back. Cloudflare's page does not give the name of this button.
- **To remove everything:** take the address away, then delete the Worker `road-kit-test` from its **Settings** page. Check the name before
  you confirm. The position of this button was not checked in the documentation.

The app and its data are in the database, so none of these steps affects them.

## For Claude: the order on the day

1. Simon does steps 1 to 15. The present site keeps working.
2. Check the address without changing anything: `/` and `/setup` redirect, `/ords/hello_api/jwt-auth/methods` answers, and a POST to
   `/ords/hello_api/jwt-auth/passkey/challenge` with `Origin: https://test.simongriffiths.io` gives 200.
3. Check that no unused setup link is waiting. A link made before the change opens the old address and does not work there afterwards.
4. Run `bin/run-sql.sh --env dev --script deploy/address/to_test_address.sql`. It changes three settings, or none.
5. Add these lines to `config/local.env`, so that a new schema gets the same address. A redeploy to the present schema does not change the
   settings, because they have values.
   `export PASSKEY_DOMAIN=test.simongriffiths.io` and `export PASSKEY_ORIGINS=https://test.simongriffiths.io`
6. Run `bin/run-browser-smoke.sh --env dev`, which now goes through the new address, and then `bin/run-endpoint-tests.sh --env dev`. Do not run
   them together.
7. Simon does steps 16 to 18.

To undo, run `deploy/address/to_oracle_address.sql` and take the two lines out of `config/local.env`. This comes before any change in Cloudflare.

## What is different at each address

| | `test.simongriffiths.io` | The Oracle address, after the change |
| --- | --- | --- |
| Password | Works | Works |
| Passkey | Works, if it was made at this address | The button is still there, and says "This app cannot use passkeys at this web address" |
| Emailed links | Open here | None open here |
| Agents and `road-cli` | Work | Work |

- **Tokens** still name the same issuer, and ORDS still fetches the signing key from the Oracle address. Neither changes.
- **`ORIGINS_ALLOWED` does not change.** The Worker replaces its own address in the `Origin` header with the Oracle one, because ORDS refuses
  an address it does not know. The address of any other site goes on unchanged, and ORDS refuses it.
- **The lockout for wrong passwords** counts per user name and caller's address. Through the Worker the database sees an address of
  Cloudflare's, not the person's. So someone who keeps entering wrong passwords for a user name can lock that name out for 15 minutes for
  others too. Other user names are not affected, and passkeys are not affected. Anyone can call the Oracle address with a made-up header, so
  the database must not trust an address that the Worker sends unless the two share a secret. That is not built.

## Sources

- Create a Worker and edit its code: <https://developers.cloudflare.com/kv/get-started/>
- Custom domains: <https://developers.cloudflare.com/workers/configuration/routing/custom-domains/>
- workers.dev: <https://developers.cloudflare.com/workers/configuration/routing/workers-dev/>
- Version URLs: <https://developers.cloudflare.com/workers/configuration/previews/>
- Rollback: <https://developers.cloudflare.com/workers/configuration/versions-and-deployments/rollbacks/>
