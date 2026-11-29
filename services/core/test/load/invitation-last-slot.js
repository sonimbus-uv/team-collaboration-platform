import http from 'k6/http';
import { check } from 'k6';
import { Counter } from 'k6/metrics';

const f = JSON.parse(open('/scripts/fixtures.json'));
const joined = new Counter('joined_ok');
const rejected = new Counter('joined_rejected');
const unexpected = new Counter('unexpected');
const people = f.joiner_tokens.length;

export const options = {
  scenarios: {
    race: { executor: 'per-vu-iterations', vus: people, iterations: 1, maxDuration: '60s' },
  },
  thresholds: {
    joined_ok: [`count==${f.slots}`],
    joined_rejected: [`count==${people - f.slots}`],
    unexpected: ['count==0'],
    checks: ['rate==1'],
  },
};

const headers = (token) => ({
  headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
});

export default function () {
  const res = http.post(
    `${f.base_url}/api/v1/invitations/join`,
    JSON.stringify({ code: f.invitation_code }),
    headers(f.joiner_tokens[__VU - 1]),
  );
  if (res.status === 201) joined.add(1);
  else if (res.status === 422) rejected.add(1);
  else unexpected.add(1);
}

export function teardown() {
  const res = http.get(`${f.base_url}/api/v1/groups/${f.group_id}/members`, headers(f.owner_token));
  const members = res.json('data').length;
  const expected = 1 + f.writer_tokens.length + f.slots;
  check(res, {
    'members = owner + writers + slots': () => members === expected,
  });
}
