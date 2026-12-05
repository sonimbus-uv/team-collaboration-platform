import http from 'k6/http';
import { check } from 'k6';

const f = JSON.parse(open('/scripts/fixtures.json'));

export const options = {
  scenarios: {
    reads: {
      executor: 'ramping-vus',
      startVUs: 1,
      stages: [
        { duration: '10s', target: 20 },
        { duration: '20s', target: 20 },
        { duration: '5s', target: 0 },
      ],
    },
  },
  thresholds: {
    http_req_duration: ['p(95)<2000'],
    http_req_failed: ['rate==0'],
    checks: ['rate==1'],
  },
};

const params = { headers: { Authorization: `Bearer ${f.owner_token}` } };

export default function () {
  const paths = [
    '/api/v1/groups',
    `/api/v1/groups/${f.group_id}`,
    `/api/v1/groups/${f.group_id}/channels`,
    `/api/v1/groups/${f.group_id}/members`,
    `/api/v1/groups/${f.group_id}/projects`,
    `/api/v1/projects/${f.project_id}/tasks`,
  ];
  const responses = http.batch(paths.map((path) => ['GET', `${f.base_url}${path}`, null, params]));
  responses.forEach((res) => check(res, { 'status 200': (r) => r.status === 200 }));
}
