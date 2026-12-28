import { expect, test } from '@playwright/test';

// Activity in a real browser, run by bin/run-agent-tests.sh with a short-lived token for
// TEST_AGENT_OWNER. Adds a todo, has the same title refused, finds both on the page, and chooses who to
// show. It deletes its todo and retires its agent; test/agents/90_cleanup.sql removes the rest. Skipped when its environment is absent.

const env = (n: string) => process.env[n] ?? '';
const ready = Boolean(env('ROAD_APP_URL') && env('TOKEN_OWNER') && env('ORDS_BASE_URL'));

const api = (path: string, init: RequestInit = {}) =>
  fetch(`${env('ORDS_BASE_URL')}${path}`, {
    ...init,
    headers: {
      Authorization: `Bearer ${env('TOKEN_OWNER')}`, 'Accept-Version': '0', 'Idempotency-Key': crypto.randomUUID(),
      // ORDS answers 400 to a request that says it carries JSON and has no body.
      ...(init.body ? { 'Content-Type': 'application/json' } : {})
    }
  }).then((r) => r.json() as Promise<Record<string, any>>);

test.describe('Activity', () => {
  test.skip(!ready, 'agent test environment not set');

  test('shows an added todo and a repeat that failed, and filters by who', async ({ page }) => {
    const title = `agent-test activity ${Date.now()}`;
    const create = () => api('/todos/', { method: 'POST', body: JSON.stringify({ title }) });
    const made = await create();
    expect(made.decision).toBe('accepted');
    const agentName = `agent-test who ${Date.now()}`;
    const agent = await api('/agents/', { method: 'POST', body: JSON.stringify({ display_name: agentName }) });

    try {
      expect(agent.decision).toBe('accepted');
      const repeat = await create();
      expect(repeat.decision).toBe('rejected');

      await page.addInitScript((t) => window.sessionStorage.setItem('auth_token', t), env('TOKEN_OWNER'));
      await page.goto(env('ROAD_APP_URL'));
      await page.getByRole('navigation', { name: 'Main' }).getByRole('link', { name: 'Activity' }).click();
      await expect(page.getByRole('heading', { level: 1 })).toHaveText('Activity');

      const today = page.getByRole('region', { name: 'Today' });
      const added = today.getByRole('listitem').filter({ hasText: `You added "${title}"` });
      const failed = today.getByRole('listitem').filter({ hasText: `You tried to add "${title}"` });
      await expect(added).toHaveCount(1);
      await expect(failed).toHaveCount(1);
      await expect(failed).toContainText(repeat.rejections[0].message);

      // The person's initials are the same on their entries as on the account button.
      const letters = page.getByRole('button', { name: /^Account menu/ }).locator('[aria-hidden="true"]').first();
      await expect(letters).toHaveText('TE');
      await expect(added.locator('[aria-hidden="true"]').first()).toHaveText(await letters.innerText());

      // The agent has done nothing, so choosing it leaves nothing to show.
      const who = page.getByRole('combobox', { name: 'Who' });
      await who.selectOption({ label: agentName });
      await expect(page.getByText('Nothing matches.')).toBeVisible();
      await expect(added).toHaveCount(0);
      await who.selectOption({ label: 'You' });
      await expect(added).toHaveCount(1);
      await expect(failed).toHaveCount(1);
    } finally {
      if (agent.result) await api(`/agents/${agent.result.agent_id}/`, { method: 'DELETE' });
      const id = made.result.todo_id as number;
      const { read_token } = await api(`/todos/${id}/`);
      await api(`/todos/${id}/`, { method: 'DELETE', body: JSON.stringify({ read_token }) });
    }
  });
});
