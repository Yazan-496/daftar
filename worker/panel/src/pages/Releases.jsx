import { useCallback, useEffect, useState } from 'react';
import { api } from '../api.js';
import { CopyButton, Empty, Field, Status, day, useStatus } from '../ui.jsx';

const BLANK = {
  id: '',
  version: '',
  versionCode: '',
  releasedAt: new Date().toISOString().slice(0, 10),
  freeEntries: 100,
  obfuscated: true,
  symbolsPath: '',
  notes: '',
};

/**
 * The exact command for the release as the form describes it.
 *
 * Typing these flags by hand is how a build ends up carrying the testing limit
 * or shipping without symbols — and neither is visible by looking at the APK
 * afterwards. Filling the form and copying the command keeps the record and the
 * artefact describing the same thing.
 */
const buildCommand = (form) =>
  `.\\run.ps1 -Build -Release -Version ${form.version || '1.0.0'}`;

export default function Releases() {
  const [rows, setRows] = useState([]);
  const [form, setForm] = useState(BLANK);
  const { status, say, fail } = useStatus();

  const load = useCallback(async () => {
    try {
      const data = await api.releases();
      setRows(data.releases);
    } catch (error) {
      fail(error);
    }
  }, [fail]);

  useEffect(() => {
    load();
  }, [load]);

  async function save() {
    try {
      await api.saveRelease(form);
      say(form.id ? 'تم التعديل.' : 'تم تسجيل الإصدار.');
      setForm(BLANK);
      load();
    } catch (error) {
      fail(error);
    }
  }

  return (
    <>
      <div className="card">
        <h2>{form.id ? 'تعديل إصدار' : 'تسجيل إصدار'}</h2>
        <p className="note">
          سجّل كل APK وزّعته. بعد أشهر يصبح هذا هو الطريق الوحيد للإجابة عن
          «أي نسخة عند هذا العميل؟» — وعن أين رموز التتبّع التي تجعل تقرير
          العطل مقروءاً.
        </p>

        <div className="grid three">
          <Field
            label="رقم الإصدار"
            mono
            placeholder="1.2.0"
            value={form.version}
            onChange={(e) => setForm({ ...form, version: e.target.value })}
          />
          <Field
            label="versionCode"
            mono
            type="number"
            value={form.versionCode}
            onChange={(e) => setForm({ ...form, versionCode: e.target.value })}
          />
          <Field
            label="التاريخ"
            type="date"
            value={form.releasedAt}
            onChange={(e) => setForm({ ...form, releasedAt: e.target.value })}
          />
        </div>

        <div className="grid three">
          <Field
            label="الحد المجاني"
            mono
            type="number"
            value={form.freeEntries}
            onChange={(e) => setForm({ ...form, freeEntries: e.target.value })}
          />
          <Field
            label="مسار الرموز"
            mono
            placeholder="build/symbols/v1.2.0"
            value={form.symbolsPath}
            onChange={(e) => setForm({ ...form, symbolsPath: e.target.value })}
          />
          <div>
            <label>التمويه</label>
            <select
              value={form.obfuscated ? '1' : '0'}
              onChange={(e) =>
                setForm({ ...form, obfuscated: e.target.value === '1' })
              }
            >
              <option value="1">مفعّل (--obfuscate)</option>
              <option value="0">غير مفعّل</option>
            </select>
          </div>
        </div>

        <Field
          label="ما الذي تغيّر"
          textarea
          value={form.notes}
          onChange={(e) => setForm({ ...form, notes: e.target.value })}
        />

        {/* The command that produces exactly what is described above, ready to
            paste. Typing these flags by hand is how a release ends up with the
            testing limit or without symbols — and neither is visible in the
            APK afterwards. */}
        <label>أمر البناء لهذا الإصدار</label>
        <pre className="command">{buildCommand(form)}</pre>
        <div className="row">
          <CopyButton value={buildCommand(form)} className="ghost">
            نسخ الأمر
          </CopyButton>
        </div>

        <div className="row">
          <button onClick={save}>{form.id ? 'حفظ التعديل' : 'تسجيل'}</button>
          {form.id && (
            <button className="ghost" onClick={() => setForm(BLANK)}>
              إلغاء
            </button>
          )}
        </div>
        <Status status={status} />
      </div>

      <div className="card">
        <h2>الإصدارات</h2>
        {rows.length === 0 ? (
          <Empty>لم يُسجَّل أي إصدار بعد.</Empty>
        ) : (
          <div className="scroll">
            <table className="data">
              <thead>
                <tr>
                  <th>الإصدار</th>
                  <th>code</th>
                  <th>التاريخ</th>
                  <th>الحد</th>
                  <th>التمويه</th>
                  <th>الرموز</th>
                  <th>ما تغيّر</th>
                  <th />
                </tr>
              </thead>
              <tbody>
                {rows.map((row) => (
                  <tr key={row.id}>
                    <td data-label="الإصدار" className="mono">{row.version}</td>
                    <td data-label="code" className="mono">{row.version_code || '—'}</td>
                    <td data-label="التاريخ">{day(row.released_at)}</td>
                    <td data-label="الحد" className="mono">{row.free_entries}</td>
                    <td data-label="التمويه">
                      <span className={`pill ${row.obfuscated ? '' : 'revoked'}`}>
                        {row.obfuscated ? 'مفعّل' : 'لا'}
                      </span>
                    </td>
                    <td data-label="الرموز" className="mono">{row.symbols_path || '—'}</td>
                    <td data-label="ما تغيّر" style={{ whiteSpace: 'pre-wrap' }}>{row.notes || '—'}</td>
                    <td data-label="" className="actions">
                      <button
                        className="ghost small"
                        onClick={() =>
                          setForm({
                            id: row.id,
                            version: row.version,
                            versionCode: row.version_code,
                            releasedAt: row.released_at,
                            freeEntries: row.free_entries,
                            obfuscated: !!row.obfuscated,
                            symbolsPath: row.symbols_path,
                            notes: row.notes,
                          })
                        }
                      >
                        تعديل
                      </button>{' '}
                      <button
                        className="danger small"
                        onClick={async () => {
                          if (!confirm(`حذف سجل الإصدار ${row.version}؟`)) return;
                          await api.deleteRelease(row.id);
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
      </div>
    </>
  );
}
