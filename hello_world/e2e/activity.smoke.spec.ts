import { expect, test } from '@playwright/test';

// Activity in a real browser, run by bin/run-agent-tests.sh with a short-lived token for
// TEST_AGENT_OWNER. Adds a todo, has the same title refused, and finds both on the page. It deletes
// its todo; test/agents/90_cleanup.sql removes the decisions. Skipped when its environment is absent.

const env = (n: string) => process.env[n] ?? '';
const ready = Boolean(env('ROAD_APP_URL') && env('TOKEN_OWNER') && env('ORDS_BASE_URL'));

const api = (path: string, init: RequestInit = {}) =>
  fetch(`${env('ORDS_BASE_URL')}${path}`, {
    ...init,
    headers: {
      Authorization: `Bearer ${env('TOKEN_OWNER')}`, 'Content-Type': 'application/json',
      'Accept-Version': '0', 'Idempotency-Key': crypto.randomUUID()
    }
  }).then((r) => r.json() as Promise<Record<string, any>>);

test.describe('Activity', () => {
  test.skip(!ready, 'agent test environment not set');

  test('shows an added todo and a refused repeat, and filters to refused', async ({ page }) => {
    const title = `agent-test activity ${Date.now()}`;
    const create = () => api('/todos/', { method: 'POST', body: JSON.stringify({ title }) });
    const made = await create();
    expect(made.decision).toBe('accepted');

    try {
      const repeat = await create();
      expect(repeat.decision).toBe('rejected');

      await page.addInitScript((t) => window.sessionStorage.setItem('auth_token', t), env('TOKEN_OWNER'));
      await page.goto(env('ROAD_APP_URL'));
      await page.getByRole('navigation', { name: 'Main' }).getByRole('link', { name: 'Activity' }).click();
      await expect(page.getByRole('heading', { level: 1 })).toHaveText('Activity');

      const today = page.getByRole('region', { name: 'Today' });
      const added = today.getByRole('listitem').filter({ hasText: `You added "${title}"` });
      const refused = today.getByRole('listitem').filter({ hasText: `You tried to add "${title}"` });
      await expect(added).toHaveCount(1);
      await expect(refused).toHaveCount(1);
      await expect(refused).toContainText(`Refused. ${repeat.rejections[0].message}`);

      // The person's initials are the same on their entries as on the account button.
      const letters = page.getByRole('button', { name: /^Account menu/ }).locator('[aria-hidden="true"]').first();
      await expect(letters).toHaveText('TE');
      await expect(added.locator('[aria-hidden="true"]').first()).toHaveText(await letters.innerText());

      const show = page.getByRole('group', { name: 'Show' });
      await show.getByRole('button', { name: 'Refused' }).click();
      await expect(refused).toHaveCount(1);
      await expect(added).toHaveCount(0);
      await show.getByRole('button', { name: 'Everything' }).click();
      await expect(added).toHaveCount(1);
    } finally {
      const id = made.result.todo_id as number;
      const { read_token } = await api(`/todos/${id}/`);
      await api(`/todos/${id}/`, { method: 'DELETE', body: JSON.stringify({ read_token }) });
    }
  });
});
