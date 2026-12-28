import { expect, test } from '@playwright/test';

// My agents in a real browser (spec-patch-15 section 4.6), run by bin/run-agent-tests.sh with a
// short-lived token for TEST_AGENT_OWNER. Creates an agent, creates a key and sees it exactly once, revokes the
// key and retires the agent. Skipped when its environment is absent, so bin/run-browser-smoke.sh
// still runs on its own.

const env = (n: string) => process.env[n] ?? '';
const ready = Boolean(env('ROAD_APP_URL') && env('TOKEN_OWNER'));

test.describe('My agents', () => {
  test.skip(!ready, 'agent test environment not set');

  test('create an agent and a key, see the key once, revoke it, retire the agent', async ({ page, context }) => {
    await context.grantPermissions(['clipboard-read', 'clipboard-write'], { origin: new URL(env('ROAD_APP_URL')).origin });
    await page.addInitScript((t) => window.sessionStorage.setItem('auth_token', t), env('TOKEN_OWNER'));
    await page.goto(new URL('agents', env('ROAD_APP_URL').replace(/\/?$/, '/')).toString());
    const name = `agent-test browser ${Date.now()}`;
    await page.getByLabel('New agent').fill(name);
    await page.getByRole('button', { name: 'Create agent' }).click();
    const card = page.locator('[data-testid^="agent-"]', { hasText: name });
    await expect(card).toBeVisible();

    await card.getByLabel(`Key name for ${name}`).fill('the test laptop');
    await card.getByRole('button', { name: 'Create a key' }).click();
    await expect(page.getByTestId('new-key-value')).toHaveText(/^[a-z]+_[0-9a-f]{48}$/);

    const panel = page.getByTestId('new-key');
    await expect(panel).toBeFocused();
    await expect(panel.getByRole('heading', { level: 2 })).toHaveText(`Connect ${name} with the key "the test laptop"`);
    await expect(panel.getByRole('heading', { level: 3 })).toHaveText([/^1\. In the .+ folder, run this command$/, '2. Paste this key when it asks', '3. Check that it worked']);
    await expect(panel.getByRole('link', { name: /How to set this up/ })).toHaveAttribute('target', '_blank');

    // The comparisons with the key give true or false, so a failure does not print it.
    const copied = async (button: string) => {
      const copy = panel.getByRole('button', { name: button, exact: true });
      await copy.click();
      await expect(copy).toHaveText('Copied');
      return page.evaluate(() => navigator.clipboard.readText());
    };
    const secret = (await page.getByTestId('new-key-value').textContent()) ?? '';
    expect(await copied('Copy command to sign in')).toMatch(/road-cli login --url https?:\/\/\S+\/api\/v1$/);
    expect((await copied('Copy key')) === secret).toBe(true);
    expect(await copied('Copy command to check')).toMatch(/road-cli whoami$/);

    await panel.getByRole('button', { name: 'Done' }).click();
    await expect(panel).toHaveCount(0);
    const kept = await page.evaluate(() => document.documentElement.outerHTML + location.href + JSON.stringify({ ...localStorage }) + JSON.stringify({ ...sessionStorage }));
    expect(kept.includes(secret)).toBe(false);
    await expect(card).toContainText('last used never');

    const confirm = (action: string) => page.getByRole('dialog').getByRole('button', { name: action }).click();
    await card.getByRole('button', { name: 'Revoke' }).click();
    await confirm('Revoke');
    await expect(card).toContainText('revoked');
    await card.getByRole('button', { name: 'Retire' }).click();
    await confirm('Retire');
    await expect(card).toContainText('retired');
  });
});
