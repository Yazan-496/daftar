import { useCallback, useEffect, useState } from 'react';
import { api } from '../api.js';
import { Empty, Field, Status, day, useStatus } from '../ui.jsx';

const BLANK = { id: '', name: '', phone: '', city: '', note: '' };

export default function Customers({ onChanged, go }) {
  const [rows, setRows] = useState([]);
  const [search, setSearch] = useState('');
  const [form, setForm] = useState(BLANK);
  const { status, say, fail } = useStatus();

  const load = useCallback(
    async (q) => {
      try {
        const data = await api.customers(q);
        setRows(data.customers);
      } catch (error) {
        fail(error);
      }
    },
    [fail],
  );

  useEffect(() => {
    const timer = setTimeout(() => load(search.trim()), 250);
    return () => clearTimeout(timer);
  }, [search, load]);

  async function save() {
    try {
      await api.saveCustomer(form);
      say(form.id ? 'تم التعديل.' : 'تمت الإضافة.');
      setForm(BLANK);
      load(search.trim());
      onChanged?.();
    } catch (error) {
      fail(error);
    }
  }

  async function remove(row) {
    if (
      !confirm(
        `حذف ${row.name}؟ اشتراكاته تبقى في السجل بلا ربط — لا يُمحى أي مفتاح.`,
      )
    ) {
      return;
    }
    try {
      await api.deleteCustomer(row.id);
      load(search.trim());
      onChanged?.();
    } catch (error) {
      fail(error);
    }
  }

  return (
    <>
      <div className="card">
        <h2>{form.id ? 'تعديل عميل' : 'عميل جديد'}</h2>
        <div className="grid">
          <Field
            label="الاسم"
            value={form.name}
            onChange={(e) => setForm({ ...form, name: e.target.value })}
          />
          <Field
            label="الهاتف"
            mono
            value={form.phone}
            onChange={(e) => setForm({ ...form, phone: e.target.value })}
          />
        </div>
        <div className="grid">
          <Field
            label="المدينة"
            value={form.city}
            onChange={(e) => setForm({ ...form, city: e.target.value })}
          />
          <Field
            label="ملاحظة"
            value={form.note}
            onChange={(e) => setForm({ ...form, note: e.target.value })}
          />
        </div>
        <div className="row">
          <button onClick={save}>{form.id ? 'حفظ التعديل' : 'إضافة'}</button>
          {form.id && (
            <button className="ghost" onClick={() => setForm(BLANK)}>
              إلغاء
            </button>
          )}
        </div>
        <Status status={status} />
      </div>

      <div className="card">
        <h2>العملاء</h2>
        <Field
          label="بحث"
          placeholder="اسم، هاتف، مدينة"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
        />

        {rows.length === 0 ? (
          <Empty>لا يوجد عملاء مطابقون.</Empty>
        ) : (
          <div className="scroll" style={{ marginTop: 12 }}>
            <table className="data">
              <thead>
                <tr>
                  <th>الاسم</th>
                  <th>الهاتف</th>
                  <th>المدينة</th>
                  <th>ملاحظة</th>
                  <th>الاشتراكات</th>
                  <th>آخر تعديل</th>
                  <th />
                </tr>
              </thead>
              <tbody>
                {rows.map((row) => (
                  <tr key={row.id}>
                    <td data-label="الاسم">{row.name}</td>
                    <td data-label="الهاتف" className="mono">{row.phone || '—'}</td>
                    <td data-label="المدينة">{row.city || '—'}</td>
                    <td data-label="ملاحظة">{row.note || '—'}</td>
                    <td data-label="الاشتراكات">{row.subscriptions ?? 0}</td>
                    <td data-label="آخر تعديل">{day(row.updated_at)}</td>
                    <td data-label="" className="actions">
                      <button
                        className="ghost small"
                        onClick={() => go('subscriptions', row.name)}
                      >
                        اشتراكاته
                      </button>{' '}
                      <button
                        className="ghost small"
                        onClick={() =>
                          setForm({
                            id: row.id,
                            name: row.name,
                            phone: row.phone,
                            city: row.city,
                            note: row.note,
                          })
                        }
                      >
                        تعديل
                      </button>{' '}
                      <button className="danger small" onClick={() => remove(row)}>
                        حذف
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </>
  );
}
