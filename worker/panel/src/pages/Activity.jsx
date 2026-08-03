import { useEffect, useState } from 'react';
import { api } from '../api.js';
import { Empty, Field, Status, moment, useStatus } from '../ui.jsx';
import { actionLabel } from './Dashboard.jsx';

export default function Activity() {
  const [rows, setRows] = useState([]);
  const [filter, setFilter] = useState('');
  const { status, fail } = useStatus();

  useEffect(() => {
    api
      .activity()
      .then((data) => setRows(data.activity))
      .catch(fail);
  }, [fail]);

  // Filtered here rather than on the server: the log is capped at 300 rows, it
  // is already in the browser, and a round trip per keystroke would be slower
  // than the filtering.
  const needle = filter.trim().toLowerCase();
  const shown = needle
    ? rows.filter((row) =>
        [row.action, actionLabel(row.action), row.subject, row.detail]
          .join(' ')
          .toLowerCase()
          .includes(needle),
      )
    : rows;

  return (
    <div className="card">
      <h2>سجل النشاط</h2>
      <p className="note">
        يُكتب ولا يُعدَّل. لا شيء في اللوحة يحرّر هذه الأسطر أو يحذفها — وهي
        تنفع تحديداً حين يبدو أن شيئاً ما جرى على غير ما تتذكّر.
      </p>
      <Field
        label="بحث"
        placeholder="إصدار، حذف، رقم اشتراك…"
        value={filter}
        onChange={(e) => setFilter(e.target.value)}
      />

      {shown.length === 0 ? (
        <Empty>لا يوجد نشاط مطابق.</Empty>
      ) : (
        <div className="scroll" style={{ marginTop: 12 }}>
          <table className="data">
            <thead>
              <tr>
                <th>الوقت</th>
                <th>الإجراء</th>
                <th>الموضوع</th>
                <th>تفاصيل</th>
              </tr>
            </thead>
            <tbody>
              {shown.map((row) => (
                <tr key={row.id}>
                  <td data-label="الوقت" style={{ whiteSpace: 'nowrap' }}>{moment(row.at)}</td>
                  <td data-label="الإجراء">{actionLabel(row.action)}</td>
                  <td data-label="الموضوع" className="mono trunc" title={row.subject}>
                    {row.subject}
                  </td>
                  <td data-label="تفاصيل">{row.detail || '—'}</td>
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
