import { useCallback, useEffect, useState } from 'react';
import { api } from '../api.js';
import { CopyButton, Empty, Field, Status, day, useStatus } from '../ui.jsx';

const WHATSAPP_MESSAGE = (key) =>
  'مفتاح تفعيل النسخة الكاملة من دفتر الحسابات:\n\n' +
  key +
  '\n\nافتح التطبيق ← القائمة ← النسخة الكاملة ← الصق المفتاح ← تفعيل.';

export default function Subscriptions({ customers, onChanged, seed = '' }) {
  // A subscription number handed over from another page lands in the issue
  // form; anything else — a customer's name from العملاء — lands in the search
  // box. Either way the work continues where it was interrupted rather than
  // restarting with a paste.
  const looksLikeNumber = /^[0-9a-f-]{20,}$/i.test(seed);

  const [rows, setRows] = useState([]);
  const [search, setSearch] = useState(looksLikeNumber ? '' : seed);
  const [form, setForm] = useState({
    licenceId: looksLikeNumber ? seed : '',
    customerId: '',
    note: '',
  });
  const [issued, setIssued] = useState(null);
  const [check, setCheck] = useState({ licenceId: '', licenceKey: '' });
  const [checkResult, setCheckResult] = useState(null);
  const { status, say, fail } = useStatus();

  const load = useCallback(
    async (q) => {
      try {
        const data = await api.subscriptions({ q });
        setRows(data.subscriptions);
      } catch (error) {
        fail(error);
      }
    },
    [fail],
  );

  // Debounced: typing a name should not put one request per keystroke on a
  // connection that may be slow.
  useEffect(() => {
    const timer = setTimeout(() => load(search.trim()), 250);
    return () => clearTimeout(timer);
  }, [search, load]);

  async function issue() {
    try {
      const data = await api.issue(form);
      setIssued(data.licenceKey);
      say('تم الإصدار وحُفظ في السجل.');
      load(search.trim());
      onChanged?.();
    } catch (error) {
      fail(error);
    }
  }

  async function save(row, changes) {
    try {
      await api.updateSubscription({
        licenceId: row.licence_id,
        customerId: changes.customerId ?? row.customer_id ?? '',
        note: changes.note ?? row.note,
        status: changes.status ?? row.status,
      });
      load(search.trim());
      onChanged?.();
    } catch (error) {
      fail(error);
    }
  }

  async function remove(row) {
    if (
      !confirm(
        'حذف سجل هذا الاشتراك؟ المفتاح الصادر يبقى صالحاً في التطبيق — الحذف ' +
          'يمحو سجلك أنت، لا تفعيل العميل.',
      )
    ) {
      return;
    }
    try {
      await api.deleteSubscription(row.licence_id);
      load(search.trim());
      onChanged?.();
    } catch (error) {
      fail(error);
    }
  }

  return (
    <>
      <div className="card">
        <h2>إصدار مفتاح</h2>
        <p className="note">
          أدخل رقم الاشتراك كما أرسله العميل من التطبيق. الإصدار مرتين لنفس
          الرقم يعطي المفتاح نفسه ويحدّث بياناته بدل أن يضيف سجلاً ثانياً.
        </p>

        <Field
          label="رقم الاشتراك"
          mono
          spellCheck={false}
          placeholder="3f9a1c20-8b4e-4d61-9f22-7ac5e0d31b88"
          value={form.licenceId}
          onChange={(e) => setForm({ ...form, licenceId: e.target.value })}
        />
        <div className="grid">
          <div>
            <label>العميل</label>
            <select
              value={form.customerId}
              onChange={(e) => setForm({ ...form, customerId: e.target.value })}
            >
              <option value="">— بدون ربط —</option>
              {customers.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                  {c.phone ? ` — ${c.phone}` : ''}
                </option>
              ))}
            </select>
          </div>
          <Field
            label="ملاحظة"
            value={form.note}
            onChange={(e) => setForm({ ...form, note: e.target.value })}
          />
        </div>

        <div className="row">
          <button onClick={issue}>إصدار المفتاح</button>
        </div>

        {issued && (
          <>
            <label>المفتاح — أرسله للعميل كما هو</label>
            <textarea className="mono" readOnly value={issued} />
            <div className="row">
              <CopyButton value={issued}>نسخ المفتاح</CopyButton>
              <CopyButton value={WHATSAPP_MESSAGE(issued)}>
                نسخ رسالة جاهزة
              </CopyButton>
            </div>
          </>
        )}
        <Status status={status} />
      </div>

      <div className="card">
        <h2>فحص مفتاح</h2>
        <p className="note">
          حين يقول عميل إن المفتاح لا يعمل: «صالح» تعني أن رقم الاشتراك الذي
          أرسله مختلف عمّا في جهازه، و«غير صالح» تعني أن المفتاح لا يخصّ هذا
          الاشتراك.
        </p>
        <Field
          label="رقم الاشتراك"
          mono
          spellCheck={false}
          value={check.licenceId}
          onChange={(e) => setCheck({ ...check, licenceId: e.target.value })}
        />
        <Field
          label="المفتاح"
          mono
          textarea
          spellCheck={false}
          value={check.licenceKey}
          onChange={(e) => setCheck({ ...check, licenceKey: e.target.value })}
        />
        <div className="row">
          <button
            className="ghost"
            onClick={async () => {
              try {
                const data = await api.verify(check.licenceId, check.licenceKey);
                setCheckResult(data.valid);
              } catch (error) {
                fail(error);
              }
            }}
          >
            فحص
          </button>
        </div>
        {checkResult !== null && (
          <div className={`status ${checkResult ? 'good' : 'bad'}`}>
            {checkResult ? 'صالح — سيقبله التطبيق.' : 'غير صالح لهذا الاشتراك.'}
          </div>
        )}
      </div>

      <div className="card">
        <h2>الاشتراكات</h2>
        <p className="note">
          «إيقاف» تسجيل عندك فقط. التطبيق يتحقق من التوقيع دون إنترنت ولا يسأل
          هذا الخادم عن شيء، فلا يُعطّل نسخة أحد.
        </p>
        <Field
          label="بحث"
          placeholder="اسم، هاتف، أو رقم اشتراك"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
        />

        {rows.length === 0 ? (
          <Empty>لا توجد اشتراكات مطابقة.</Empty>
        ) : (
          <div className="scroll" style={{ marginTop: 12 }}>
            <table className="data">
              <thead>
                <tr>
                  <th>التاريخ</th>
                  <th>العميل</th>
                  <th>ملاحظة</th>
                  <th>رقم الاشتراك</th>
                  <th>الحالة</th>
                  <th />
                </tr>
              </thead>
              <tbody>
                {rows.map((row) => (
                  <SubscriptionRow
                    key={row.licence_id}
                    row={row}
                    customers={customers}
                    onSave={save}
                    onDelete={remove}
                  />
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </>
  );
}

function SubscriptionRow({ row, customers, onSave, onDelete }) {
  const [note, setNote] = useState(row.note);
  const [customerId, setCustomerId] = useState(row.customer_id ?? '');

  // The row is the source of truth after a reload; without this, editing one
  // row and refreshing would leave the old text in the box.
  useEffect(() => {
    setNote(row.note);
    setCustomerId(row.customer_id ?? '');
  }, [row.note, row.customer_id]);

  const dirty = note !== row.note || customerId !== (row.customer_id ?? '');

  return (
    <tr>
      <td data-label="التاريخ">{day(row.created_at)}</td>
      <td data-label="العميل">
        <select value={customerId} onChange={(e) => setCustomerId(e.target.value)}>
          <option value="">— بدون ربط —</option>
          {customers.map((c) => (
            <option key={c.id} value={c.id}>
              {c.name}
            </option>
          ))}
        </select>
      </td>
      <td data-label="ملاحظة">
        <input value={note} onChange={(e) => setNote(e.target.value)} />
      </td>
      <td
        data-label="رقم الاشتراك"
        className="mono trunc"
        title={row.licence_id}
      >
        {row.licence_id}
      </td>
      <td data-label="الحالة">
        <span className={`pill ${row.status === 'revoked' ? 'revoked' : ''}`}>
          {row.status === 'revoked' ? 'موقوف' : 'فعّال'}
        </span>
      </td>
      <td data-label="" className="actions">
        <CopyButton value={row.licence_key}>نسخ المفتاح</CopyButton>{' '}
        <button
          className="ghost small"
          disabled={!dirty}
          onClick={() => onSave(row, { note, customerId })}
        >
          حفظ
        </button>{' '}
        <button
          className="ghost small"
          onClick={() =>
            onSave(row, {
              note,
              customerId,
              status: row.status === 'revoked' ? 'active' : 'revoked',
            })
          }
        >
          {row.status === 'revoked' ? 'تفعيل' : 'إيقاف'}
        </button>{' '}
        <button className="danger small" onClick={() => onDelete(row)}>
          حذف
        </button>
      </td>
    </tr>
  );
}
