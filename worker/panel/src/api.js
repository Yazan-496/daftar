// The only place that talks to the Worker.
//
// Every call carries the session cookie automatically; a 401 means the session
// expired, and the app drops back to the login screen rather than showing a
// screenful of failed requests.

async function call(path, options = {}) {
  const response = await fetch(path, {
    credentials: 'same-origin',
    ...options,
    headers: { 'content-type': 'application/json', ...(options.headers ?? {}) },
  });

  const data = await response.json().catch(() => ({}));
  if (response.status === 401) {
    const error = new Error(data.error ?? 'unauthorised');
    error.unauthorised = true;
    throw error;
  }
  if (!response.ok) throw new Error(data.error ?? `HTTP ${response.status}`);
  return data;
}

const post = (path, body) =>
  call(path, { method: 'POST', body: JSON.stringify(body ?? {}) });

const query = (params) => {
  const search = new URLSearchParams(
    Object.entries(params ?? {}).filter(([, value]) => value),
  ).toString();
  return search ? `?${search}` : '';
};

export const api = {
  session: () => call('/api/session'),
  login: (password) => post('/api/login', { password }),
  logout: () => post('/api/logout'),

  overview: () => call('/api/overview'),
  selfTest: () => call('/api/self-test'),

  customers: (q) => call(`/api/customers${query({ q })}`),
  saveCustomer: (customer) => post('/api/customers/save', customer),
  deleteCustomer: (id) => post('/api/customers/delete', { id }),

  subscriptions: (params) => call(`/api/subscriptions${query(params)}`),
  issue: (subscription) => post('/api/subscriptions/issue', subscription),
  updateSubscription: (subscription) =>
    post('/api/subscriptions/update', subscription),
  deleteSubscription: (licenceId) =>
    post('/api/subscriptions/delete', { licenceId }),
  verify: (licenceId, licenceKey) => post('/api/verify', { licenceId, licenceKey }),

  releases: () => call('/api/releases'),
  saveRelease: (release) => post('/api/releases/save', release),
  deleteRelease: (id) => post('/api/releases/delete', { id }),

  installs: () => call('/api/installs'),
  deleteInstall: (licenceId) => post('/api/installs/delete', { licenceId }),

  activity: () => call('/api/activity'),
};
