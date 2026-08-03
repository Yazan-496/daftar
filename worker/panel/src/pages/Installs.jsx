import { useCallback, useEffect, useMemo, useState } from 'react';
import { api } from '../api.js';
import {
  CopyButton,
  day,
  Empty,
  Field,
  Skeleton,
  Status,
  moment,
  useStatus,
} from '../ui.jsx';

/** Eight tenths of the allowance: close enough to reach them before they stop. */
const isNearLimit = (row) =>
  !row.activated && row.free_limit > 0 && row.entries >= row.free_limit * 0.8;

const THIRTY_DAYS = 30 * 24 * 60 * 60 * 1000;
const isActive = (row) => Date.now() - new Date(row.last_seen).getTime() < THIRTY_DAYS;

const FILTERS = {
  state: {
    label: 'الحالة',
    options: [
      ['all', 'الكل'],
      ['near', 'اقترب من الحد'],
      ['free', 'مجاني'],
      ['activated', 'مفعّل'],
    ],
    test: (row, value) =>
      value === 'all' ||
      (value === 'near' && isNearLimit(row)) ||
      (value === 'free' && !row.activated) ||
      (value === 'activated' && !!row.activated),
  },
  build: {
    label: 'نوع البناء',
    options: [
      ['all', 'الكل'],
      ['release', 'release'],
      ['debug', 'debug'],
      ['profile', 'profile'],
    ],
    test: (row, value) => value === 'all' || (row.build_mode || '') === value,
  },
  seen: {
    label: 'آخر ظهور',
    options: [
      ['all', 'الكل'],
      ['active', 'خلال ٣٠ يوماً'],
      ['stale', 'أقدم من ٣٠ يوماً'],
    ],
    test: (row, value) =>
      value === 'all' ||
      (value === 'active' && isActive(row)) ||
      (value === 'stale' && !isActive(row)),
  },
};

export default function Installs({ go }) {
  const [data, setData] = useState(null);
  const [text, setText] = useState('');
  const [filters, setFilters] = useState({
    state: 'all',
    build: 'all',
    seen: 'all',
    version: 'all',
  });
  const { status, fail } = useStatus();

  const load = useCallback(() => {
    api.installs().then(setData).catch(fail);
  }, [fail]);

  useEffect(load, [load]);

  const rows = data?.installs ?? [];
  const latest = data?.latestVersion ?? '';

  // Built from what is actually out there, so the list only ever offers a
  // version some phone is really running.
  const versions = useMemo(
    () => [...new Set(rows.map((row) => row.version).filter(Boolean))].sort().reverse(),
    [rows],
  );

  const needle = text.trim().toLowerCase();
  const shown = rows.filter((row) => {
    for (const [key, filter] of Object.entries(FILTERS)) {
      if (!filter.test(row, filters[key])) return false;
    }
    if (filters.version !== 'all' && row.version !== filters.version) return false;
    if (!needle) return true;
    return [
      row.licence_id,
      row.version,
      row.customer_name,
      row.platform,
      row.device_name,
      row.google_email,
    ]
      .join(' ')
      .toLowerCase()
      .includes(needle);
  });

  if (!data) {
    return (
      <div className="card">
        <h2>الأجهزة</h2>
        <Skeleton height={200} />
      </div>
    );
  }

  const waiting = rows.filter(isNearLimit).length;
  const behind = rows.filter((row) => latest && row.version && row.version !== latest).length;

  return (
    <div className="card">
      <h2>الأجهزة</h2>
      <p className="note">
        أرضية لا مجموع: جهاز بلا إنترنت لا يظهر هنا أبداً، وكذلك كل نسخة وُزّعت
        قبل إضافة عنوان اللوحة إلى البناء.
      </p>

      {waiting > 0 && (
        <div className="status bad">
          {waiting} اقترب من نهاية النسخة المجانية — أرسل له مفتاحاً قبل أن يتوقف.
        </div>
      )}
      {behind > 0 && (
        <div className="status" style={{ color: 'var(--warn)' }}>
          {behind} على إصدار أقدم من {latest}.
        </div>
      )}

      <div className="filters">
        {Object.entries(FILTERS).map(([key, filter]) => (
          <div key={key}>
            <label>{filter.label}</label>
            <select
              value={filters[key]}
              onChange={(e) => setFilters({ ...filters, [key]: e.target.value })}
            >
              {filter.options.map(([value, label]) => (
                <option key={value} value={value}>
                  {label}
                </option>
              ))}
            </select>
          </div>
        ))}
        <div>
          <label>الإصدار</label>
          <select
            value={filters.version}
            onChange={(e) => setFilters({ ...filters, version: e.target.value })}
          >
            <option value="all">الكل</option>
            {versions.map((version) => (
              <option key={version} value={version}>
                {version}
                {version === latest ? ' (الأحدث)' : ''}
              </option>
            ))}
          </select>
        </div>
        <Field
          label="بحث"
          placeholder="رقم اشتراك، عميل، جهاز، بريد"
          value={text}
          onChange={(e) => setText(e.target.value)}
        />
      </div>

      <p className="note">
        {shown.length} من {rows.length}
      </p>

      {shown.length === 0 ? (
        <Empty>لا يوجد جهاز مطابق.</Empty>
      ) : (
        <div className="scroll">
          <table className="data">
            <thead>
              <tr>
                <th>آخر ظهور</th>
                <th>الجهاز</th>
                <th>العميل</th>
                <th>الإصدار</th>
                <th>البناء</th>
                <th>السجلات</th>
                <th>الحالة</th>
                <th>رقم الاشتراك</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {shown.map((row) => (
                <tr key={row.licence_id}>
                  <td data-label="آخر ظهور" style={{ whiteSpace: 'nowrap' }}>
                    {moment(row.last_seen)}
                    <div className={`hint ${isActive(row) ? '' : 'warn'}`}>
                      {isActive(row)
                        ? `منذ ${day(row.first_seen)}`
                        : 'لم يُفتح منذ شهر'}
                    </div>
                  </td>
                  <td data-label="الجهاز">
                    {row.device_name || '—'}
                    {row.google_email && (
                      <div className={`hint ${row.same_email > 1 ? 'warn' : ''}`}>
                        {row.google_email}
                        {row.same_email > 1 && ` · ${row.same_email} أجهزة`}
                      </div>
                    )}
                  </td>
                  <td data-label="العميل">{row.customer_name || '—'}</td>
                  <td data-label="الإصدار" className="mono">
                    {row.version || '—'}
                    {latest && row.version && row.version !== latest && (
                      <div className="hint warn">أقدم من {latest}</div>
                    )}
                  </td>
                  <td data-label="البناء">
                    <span
                      className={`pill ${row.build_mode === 'release' ? '' : 'quiet'}`}
                    >
                      {row.build_mode || '—'}
                    </span>
                    {row.platform && <div className="hint">{row.platform}</div>}
                  </td>
                  <td data-label="السجلات">
                    <Usage row={row} />
                  </td>
                  <td data-label="الحالة">
                    {row.activated ? (
                      <span className="pill">مفعّل</span>
                    ) : isNearLimit(row) ? (
                      <span className="pill revoked">على وشك الانتهاء</span>
                    ) : (
                      <span className="pill quiet">مجاني</span>
                    )}
                  </td>
                  <td
                    data-label="رقم الاشتراك"
                    className="mono trunc"
                    title={row.licence_id}
                  >
                    {row.licence_id}
                  </td>
                  <td data-label="" className="actions">
                    {!row.issued && (
                      <>
                        <button
                          className="ghost small"
                          onClick={() => go('subscriptions', row.licence_id)}
                        >
                          إصدار مفتاح
                        </button>{' '}
                      </>
                    )}
                    <CopyButton value={row.licence_id}>نسخ الرقم</CopyButton>{' '}
                    <button
                      className="danger small"
                      onClick={async () => {
                        if (
                          !confirm('حذف سجل هذا الجهاز؟ سيعود عند أول تشغيل متصل.')
                        ) {
                          return;
                        }
                        await api.deleteInstall(row.licence_id);
                        load();
                      }}
                    >
                      حذف
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
      <Status status={status} />
    </div>
  );
}

/** The count, and how much of the allowance it is — a number alone says little. */
function Usage({ row }) {
  if (row.activated) {
    return <span style={{ color: 'var(--text-dim)' }}>{row.entries}</span>;
  }
  if (!row.free_limit) return <>{row.entries}</>;

  const share = Math.min(1, row.entries / row.free_limit);
  return (
    <div className="usage">
      <span>
        {row.entries} / {row.free_limit}
      </span>
      <span className="usage-track">
        <span
          className="usage-fill"
          style={{
            width: `${share * 100}%`,
            background: isNearLimit(row) ? 'var(--critical)' : 'var(--ink)',
          }}
        />
      </span>
    </div>
  );
}
