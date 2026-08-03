import { useCallback, useEffect, useState } from 'react';
import { api } from './api.js';
import { Field, LedgerMark, Status, useStatus, useTheme } from './ui.jsx';
import Dashboard from './pages/Dashboard.jsx';
import Subscriptions from './pages/Subscriptions.jsx';
import Customers from './pages/Customers.jsx';
import Installs from './pages/Installs.jsx';
import Releases from './pages/Releases.jsx';
import Activity from './pages/Activity.jsx';
import Docs from './pages/Docs.jsx';

/** Each entry says what the page is *for*, not only what it is called. */
const SECTIONS = [
  {
    id: 'dashboard',
    label: 'لوحة المعلومات',
    sub: 'الاستخدام وحالة الخادم',
    title: 'لوحة المعلومات',
    lede: 'من يستخدم التطبيق، ومن اقترب من نهاية النسخة المجانية، وهل يوقّع الخادم مفاتيح يقبلها التطبيق.',
  },
  {
    id: 'subscriptions',
    label: 'الاشتراكات',
    sub: 'إصدار المفاتيح وفحصها',
    title: 'الاشتراكات',
    lede: 'أصدر مفتاحاً لرقم اشتراك، أو افحص مفتاحاً يقول عميل إنه لا يعمل.',
  },
  {
    id: 'installs',
    label: 'المستخدمون',
    sub: 'من فتح التطبيق فعلاً',
    title: 'المستخدمون',
    lede: 'كل جهاز فتح التطبيق ووصل إلى الإنترنت مرة على الأقل. لا يصل من الجهاز شيء عن الدفتر — رقم الاشتراك والإصدار وعدد السجلات فقط.',
  },
  {
    id: 'customers',
    label: 'العملاء',
    sub: 'من دفع وكيف تصل إليه',
    title: 'العملاء',
    lede: 'العميل الواحد قد يحمل أكثر من اشتراك: محل ثانٍ، هاتف ابنه، جهاز بُدِّل دون استعادة نسخة.',
  },
  {
    id: 'releases',
    label: 'الإصدارات',
    sub: 'ما الذي وزّعته ومتى',
    title: 'الإصدارات',
    lede: 'سجّل كل APK وزّعته. بعد أشهر يصبح هذا هو الطريق الوحيد للإجابة عن «أي نسخة عند هذا العميل؟» وأين رموز تتبّعها.',
  },
  {
    id: 'activity',
    label: 'النشاط',
    sub: 'سجل ما جرى هنا',
    title: 'سجل النشاط',
    lede: 'يُكتب ولا يُعدَّل. ينفع تحديداً حين يبدو أن شيئاً جرى على غير ما تتذكّر.',
  },
  {
    id: 'docs',
    label: 'الدليل',
    sub: 'البناء والتوقيع والنشر',
    title: 'دليل البناء والإصدار',
    lede: 'كل ما يلزم لبناء دفتر الحسابات وإصداره وتوزيعه، ولماذا هو هكذا.',
  },
];

/**
 * The route lives in the hash: `#tab` or `#tab/argument`.
 *
 * The argument is how one page hands work to another — a subscription number
 * from المستخدمون, a customer's name from العملاء — so "issue a key for this
 * person" is one click rather than a copy, a tab change and a paste.
 */
const routeFromHash = () => {
  const [id, ...rest] = window.location.hash.replace('#', '').split('/');
  return {
    tab: SECTIONS.some((s) => s.id === id) ? id : 'dashboard',
    arg: decodeURIComponent(rest.join('/')),
  };
};

export default function App() {
  const [signedIn, setSignedIn] = useState(null);
  const [route, setRoute] = useState(routeFromHash);
  const [customers, setCustomers] = useState([]);
  const [theme, setTheme] = useTheme();

  useEffect(() => {
    api
      .session()
      .then(() => setSignedIn(true))
      .catch(() => setSignedIn(false));
  }, []);

  useEffect(() => {
    const onHash = () => setRoute(routeFromHash());
    window.addEventListener('hashchange', onHash);
    return () => window.removeEventListener('hashchange', onHash);
  }, []);

  // Held here rather than fetched by each page: two pages need the list to fill
  // a dropdown, and it changes rarely.
  const loadCustomers = useCallback(() => {
    if (!signedIn) return;
    api
      .customers()
      .then((data) => setCustomers(data.customers))
      .catch(() => setCustomers([]));
  }, [signedIn]);

  useEffect(loadCustomers, [loadCustomers]);

  if (signedIn === null) return null;
  if (!signedIn) return <Login onIn={() => setSignedIn(true)} />;

  const go = (id, arg) => {
    const hash = arg ? `${id}/${encodeURIComponent(arg)}` : id;
    window.location.hash = hash;
    setRoute({ tab: id, arg: arg ?? '' });
    window.scrollTo({ top: 0 });
  };

  const section = SECTIONS.find((s) => s.id === route.tab);

  return (
    <div className="shell">
      <div className="layout">
        <aside className="side">
          <div className="brand">
            <LedgerMark size={36} />
            <div>
              <h1>دفتر الحسابات</h1>
              <p>لوحة الإدارة</p>
            </div>
          </div>

          <nav>
            {SECTIONS.map((item) => (
              <button
                key={item.id}
                className={route.tab === item.id ? 'on' : ''}
                onClick={() => go(item.id)}
              >
                <span className="label">{item.label}</span>
              </button>
            ))}
          </nav>

          <div className="foot">
            <ThemeButton theme={theme} setTheme={setTheme} />
            <button
              className="ghost small"
              onClick={async () => {
                await api.logout();
                setSignedIn(false);
              }}
            >
              خروج
            </button>
          </div>
        </aside>

        <main>
          <div className="page-head">
            <h2>{section.title}</h2>
            <p>{section.lede}</p>
          </div>

          {/* Keyed on the route so moving between pages replays the stagger —
              the page assembles rather than swapping in place. */}
          <div className="enter" key={`${route.tab}/${route.arg}`}>
            {route.tab === 'dashboard' && <Dashboard go={go} />}
            {route.tab === 'subscriptions' && (
              <Subscriptions
                customers={customers}
                onChanged={loadCustomers}
                seed={route.arg}
              />
            )}
            {route.tab === 'installs' && <Installs go={go} />}
            {route.tab === 'customers' && (
              <Customers onChanged={loadCustomers} go={go} />
            )}
            {route.tab === 'releases' && <Releases />}
            {route.tab === 'activity' && <Activity />}
            {route.tab === 'docs' && <Docs />}
          </div>
        </main>
      </div>
    </div>
  );
}

/** Three states, one control: follow the system, or override it either way. */
function ThemeButton({ theme, setTheme }) {
  const next = { auto: 'light', light: 'dark', dark: 'auto' };
  const label = { auto: 'حسب النظام', light: 'فاتح', dark: 'داكن' };
  const glyph = { auto: '◐', light: '☀', dark: '☾' };

  return (
    <button
      className="icon-button"
      title={`المظهر: ${label[theme]}`}
      aria-label={`المظهر: ${label[theme]}`}
      onClick={() => setTheme(next[theme])}
    >
      {glyph[theme]}
    </button>
  );
}

function Login({ onIn }) {
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const { status, fail } = useStatus();

  async function submit(event) {
    event.preventDefault();
    setBusy(true);
    try {
      await api.login(password);
      onIn();
    } catch (error) {
      fail(error);
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="login">
      <div className="brand">
        <LedgerMark size={40} />
        <div>
          <h1 style={{ fontSize: 17, margin: 0 }}>لوحة دفتر الحسابات</h1>
          <p className="note" style={{ margin: 0 }}>
            إصدار مفاتيح التفعيل وإدارة العملاء
          </p>
        </div>
      </div>
      <form className="card" onSubmit={submit}>
        <Field
          label="كلمة المرور"
          type="password"
          autoComplete="current-password"
          autoFocus
          value={password}
          onChange={(e) => setPassword(e.target.value)}
        />
        <div className="row">
          <button type="submit" disabled={busy || !password}>
            {busy ? 'جارٍ الدخول…' : 'دخول'}
          </button>
        </div>
        <Status status={status} />
      </form>
    </div>
  );
}
