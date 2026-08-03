import { useEffect, useState } from 'react';
import { api } from '../api.js';
import {
  AnimatedNumber,
  Empty,
  Skeleton,
  Status,
  day,
  moment,
  useStatus,
} from '../ui.jsx';

const ACTION_LABELS = {
  'licence.issue': 'إصدار مفتاح',
  'licence.active': 'تفعيل اشتراك',
  'licence.revoked': 'إيقاف اشتراك',
  'licence.delete': 'حذف اشتراك',
  'customer.create': 'عميل جديد',
  'customer.update': 'تعديل عميل',
  'customer.delete': 'حذف عميل',
  'release.create': 'تسجيل إصدار',
  'release.update': 'تعديل إصدار',
  'release.delete': 'حذف إصدار',
};

export const actionLabel = (action) => ACTION_LABELS[action] ?? action;

export default function Dashboard({ go }) {
  const [data, setData] = useState(null);
  const [check, setCheck] = useState(null);
  const { status, fail } = useStatus();

  useEffect(() => {
    api.overview().then(setData).catch(fail);
    // Run on arrival rather than behind a button: a panel issuing keys the app
    // would reject is worth finding out about immediately, not the first time a
    // customer says the key does not work.
    api.selfTest().then(setCheck).catch(fail);
  }, [fail]);

  if (!data) {
    return (
      <>
        <div className="stats">
          {[0, 1, 2, 3].map((i) => (
            <Skeleton key={i} height={94} style={{ borderRadius: 16 }} />
          ))}
        </div>
        <Skeleton height={220} style={{ borderRadius: 16 }} />
        <Status status={status} />
      </>
    );
  }

  const peak = Math.max(1, ...data.byMonth.map((m) => m.count));

  return (
    <>
      <div className="stats">
        <Stat n={data.installs ?? 0} k="جهاز يستخدم التطبيق" />
        <Stat n={data.activeInstalls ?? 0} k="نشط هذا الشهر" />
        <Stat
          n={data.nearLimit ?? 0}
          k="اقترب من الحد"
          tone={data.nearLimit > 0 ? 'is-critical' : 'is-quiet'}
          onClick={data.nearLimit > 0 ? () => go('installs') : undefined}
        />
        <Stat n={data.subscriptions} k="اشتراك مفعّل" />
      </div>

      <div className="card">
        <h2>الاشتراكات شهرياً</h2>
        <p className="note">آخر اثني عشر شهراً فيها نشاط.</p>
        {data.byMonth.length === 0 ? (
          <Empty>لا توجد بيانات بعد.</Empty>
        ) : (
          <div className="chart">
            <div className="bars">
              {data.byMonth.map((month, i) => (
                <div className="bar" key={month.month}>
                  <div className="count">{month.count}</div>
                  <div className="track">
                    <div
                      className="fill"
                      style={{
                        height: `${(month.count / peak) * 100}%`,
                        animationDelay: `${i * 45}ms`,
                      }}
                    />
                  </div>
                  <div className="label">{month.month.slice(2)}</div>
                </div>
              ))}
            </div>
          </div>
        )}
      </div>

      <div className="card">
        <h2>حالة الخادم</h2>
        {check ? (
          <>
            <div className={`status ${check.ok ? 'good' : 'bad'}`}>
              {check.ok
                ? 'يوقّع ويتحقق بنجاح.'
                : 'يوقّع لكن التحقق فشل — راجع إعدادات Ed25519.'}
            </div>
            <label>المفتاح العام</label>
            <textarea className="mono" readOnly rows={2} value={check.publicKey} />
            <p className="note">
              يجب أن تطابق هذه القيمة <code>Licence.publicKey</code> في{' '}
              <code>lib/core/licence.dart</code>. مشتقّة من المفتاح السري
              المخزَّن هنا، فلا يمكن أن تدّعي اللوحة قيمة لا يقبلها التطبيق.
            </p>
          </>
        ) : (
          <Skeleton height={54} />
        )}
      </div>

      <div className="card">
        <h2>آخر إصدار</h2>
        {data.latestRelease ? (
          <p className="note" style={{ fontSize: 13.5, color: 'var(--text)' }}>
            <b className="mono">{data.latestRelease.version}</b> — بتاريخ{' '}
            {day(data.latestRelease.released_at)}، بحدّ مجاني{' '}
            {data.latestRelease.free_entries}
            {data.latestRelease.obfuscated ? '، مموَّه' : '، بلا تمويه'}.
          </p>
        ) : (
          <Empty>لم يُسجَّل أي إصدار بعد.</Empty>
        )}
      </div>

      <div className="card">
        <h2>آخر النشاط</h2>
        {data.recent.length === 0 ? (
          <Empty>لا يوجد نشاط.</Empty>
        ) : (
          <div className="scroll">
            <table className="data">
              <tbody>
                {data.recent.map((row) => (
                  <tr key={row.id}>
                    <td data-label="الوقت" style={{ whiteSpace: 'nowrap', color: 'var(--text-dim)' }}>
                      {moment(row.at)}
                    </td>
                    <td data-label="الإجراء">{actionLabel(row.action)}</td>
                    <td data-label="الموضوع" className="mono trunc" title={row.subject}>
                      {row.subject}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>

      <Status status={status} />
    </>
  );
}

const Stat = ({ n, k, tone = '', onClick }) => {
  const body = (
    <>
      <div className="stat-value">
        <AnimatedNumber value={n} />
      </div>
      <div className="stat-key">{k}</div>
    </>
  );
  // A figure worth acting on is a way to act on it. The rest are just figures,
  // and dressing them as buttons would teach the eye to ignore the one that is.
  return onClick ? (
    <button className={`stat is-link ${tone}`} onClick={onClick}>
      {body}
    </button>
  ) : (
    <div className={`stat ${tone}`}>{body}</div>
  );
};
