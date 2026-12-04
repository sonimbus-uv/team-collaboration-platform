import http from 'k6/http';
import { check } from 'k6';
import { Counter } from 'k6/metrics';

const f = JSON.parse(open('/scripts/fixtures.json'));
const won = new Counter('update_ok');
const conflict = new Counter('update_conflict');
const unexpected = new Counter('unexpected');
const writers = f.writer_tokens.length;

export const options = {
  scenarios: {
    race: { executor: 'per-vu-iterations', vus: writers, iterations: 1, maxDuration: '60s' },
  },
  thresholds: {
    update_ok: ['count==1'],
    update_conflict: [`count==${writers - 1}`],
    unexpected: ['count==0'],
    checks: ['rate==1'],
  },
};

const headers = (token) => ({
  headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
});

export default function () {
  const res = http.patch(
    `${f.base_url}/api/v1/tasks/${f.task_id}`,
    JSON.stringify({ version: f.task_version, title: `Editada por ${__VU}` }),
    headers(f.writer_tokens[__VU - 1]),
  );
  if (res.status === 200) won.add(1);
  else if (res.status === 409) {
    conflict.add(1);
    check(res, { 'conflict carries the current task': (r) => r.json('current.version') === f.task_version + 1 });
  } else unexpected.add(1);
}

export function teardown() {
  const res = http.get(`${f.base_url}/api/v1/tasks/${f.task_id}`, headers(f.owner_token));
  check(res, { 'version moved exactly once': (r) => r.json('data.version') === f.task_version + 1 });
}
