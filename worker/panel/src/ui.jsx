import { useEffect, useRef, useState } from 'react';

/**
 * Dates in Latin figures, always.
 *
 * `toLocaleDateString('ar-EG')` renders ٢٠٢٦/٠٨/٠٣, which is correct Arabic and
 * wrong here: every other number on the page — counts, versions, limits — is
 * Latin, and two numbering systems in one table is two things to read instead
 * of one. Formatted by hand rather than with a locale tag so it cannot drift
 * with the browser's idea of the region.
 */
const pad = (n) => String(n).padStart(2, '0');

export const day = (value) => {
  if (!value) return '—';
  const d = new Date(value);
  return `${d.getFullYear()}/${pad(d.getMonth() + 1)}/${pad(d.getDate())}`;
};

export const moment = (value) => {
  if (!value) return '—';
  const d = new Date(value);
  return `${day(value)} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
};

/**
 * The app's launcher mark, redrawn small.
 *
 * The panel and the phone are the same product, and the fastest way to say so
 * is the thing the shopkeeper already taps every morning. Simplified for the
 * size it is actually used at: bands, stars and rules survive at 30px, the
 * dollar's counters do not.
 */
export function LedgerMark({ size = 30 }) {
  // Larger and wider apart than the real flag. At the size this is actually
  // drawn — 34px in a toolbar — accurate stars collapse into three specks.
  const star = (cx) =>
    Array.from({ length: 10 }, (_, i) => {
      const angle = Math.PI / 2 + (i * Math.PI) / 5;
      const r = i % 2 === 0 ? 7.6 : 2.9;
      return `${cx + r * Math.cos(angle)},${50 - r * Math.sin(angle)}`;
    }).join(' ');

  return (
    <svg
      className="mark"
      width={size}
      height={size}
      viewBox="0 0 100 100"
      role="img"
      aria-label="دفتر الحسابات"
    >
      <defs>
        <clipPath id="mark-disc">
          <circle cx="50" cy="50" r="50" />
        </clipPath>
      </defs>
      <g clipPath="url(#mark-disc)">
        <rect width="100" height="33.3" fill="#007a3d" />
        <rect y="33.3" width="100" height="33.4" fill="#ffffff" />
        <rect y="66.7" width="100" height="33.3" fill="#111111" />
        {[28, 50, 72].map((cx) => (
          <polygon key={cx} points={star(cx)} fill="#ce1126" />
        ))}
        <rect x="16" y="77" width="68" height="6" rx="3" fill="#ffffff" />
        <rect x="27" y="89" width="46" height="6" rx="3" fill="#ffffff" />
      </g>
      {/* The rim takes the page's own line colour rather than the flag's black.
          On the dark ground the black third and a black rim are within a few
          points of the background, and the bottom of the disc simply vanished. */}
      <circle
        cx="50"
        cy="50"
        r="48"
        fill="none"
        stroke="currentColor"
        strokeWidth="4"
      />
    </svg>
  );
}

/**
 * Counts up to a figure once, on arrival.
 *
 * Not decoration: on a page whose whole job is "how is this going", a number
 * that moves draws the eye to the number. It settles in under a second and is
 * skipped entirely when the reader has asked for less motion.
 */
export function AnimatedNumber({ value, duration = 620 }) {
  const [shown, setShown] = useState(value);
  const from = useRef(value);

  useEffect(() => {
    const target = Number(value) || 0;
    const start = Number(from.current) || 0;
    from.current = target;

    if (
      start === target ||
      window.matchMedia('(prefers-reduced-motion: reduce)').matches
    ) {
      setShown(target);
      return undefined;
    }

    let raf = 0;
    const began = performance.now();
    const tick = (at) => {
      const t = Math.min(1, (at - began) / duration);
      // Ease-out cubic: fast to most of the way, then settles.
      const eased = 1 - (1 - t) ** 3;
      setShown(Math.round(start + (target - start) * eased));
      if (t < 1) raf = requestAnimationFrame(tick);
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [value, duration]);

  return <>{shown}</>;
}

/**
 * A line that says what just happened, and then stops saying it.
 *
 * Errors stay until something replaces them; confirmations clear themselves,
 * because a stale "تم الحفظ" beside a form is worse than silence.
 */
export function useStatus() {
  const [status, setStatus] = useState(null);

  useEffect(() => {
    if (!status || status.kind === 'bad') return undefined;
    const timer = setTimeout(() => setStatus(null), 4000);
    return () => clearTimeout(timer);
  }, [status]);

  return {
    status,
    say: (message, kind = 'good') => setStatus({ message, kind }),
    fail: (error) =>
      setStatus({ message: String(error?.message ?? error), kind: 'bad' }),
    clear: () => setStatus(null),
  };
}

export const Status = ({ status }) =>
  status ? (
    <div className={`status ${status.kind === 'bad' ? 'bad' : 'good'}`}>
      {status.message}
    </div>
  ) : null;

export function Field({ label, mono, textarea, ...props }) {
  const Tag = textarea ? 'textarea' : 'input';
  return (
    <div>
      <label>{label}</label>
      <Tag className={mono ? 'mono' : undefined} {...props} />
    </div>
  );
}

/** Copies, and says so where the eye already is — on the button itself. */
export function CopyButton({ value, children = 'نسخ', className = 'ghost small' }) {
  const [copied, setCopied] = useState(false);
  return (
    <button
      type="button"
      className={className}
      onClick={async () => {
        await navigator.clipboard.writeText(value ?? '');
        setCopied(true);
        setTimeout(() => setCopied(false), 1500);
      }}
    >
      {copied ? 'تم النسخ ✓' : children}
    </button>
  );
}

export const Empty = ({ children }) => <p className="empty">{children}</p>;

/** Holds the shape of what is coming, so the page does not jump when it lands. */
export const Skeleton = ({ height = 16, width = '100%', style }) => (
  <div className="skeleton" style={{ height, width, ...style }} />
);

/** Follows the OS until the reader says otherwise, then remembers. */
export function useTheme() {
  const [theme, setTheme] = useState(() => localStorage.getItem('theme') ?? 'auto');

  useEffect(() => {
    if (theme === 'auto') {
      document.documentElement.removeAttribute('data-theme');
      localStorage.removeItem('theme');
    } else {
      document.documentElement.setAttribute('data-theme', theme);
      localStorage.setItem('theme', theme);
    }
  }, [theme]);

  return [theme, setTheme];
}

/**
 * One table definition, two shapes.
 *
 * Wide screens get a real table, because columns of figures are read by
 * comparing down them. Narrow screens get the same rows as stacked records with
 * their labels beside the values — a table squeezed into 375px is either an
 * unreadable smear or a horizontal scroll nobody discovers.
 *
 * Both come from this one DOM: every cell carries its column name, and the CSS
 * turns the table into cards below the breakpoint. Rendering two trees would
 * mean two places for a column to be added and one of them to be forgotten.
 */
export function DataTable({ columns, rows, rowKey, empty = 'لا توجد بيانات.' }) {
  if (!rows.length) return <Empty>{empty}</Empty>;

  return (
    <div className="scroll">
      <table className="data">
        <thead>
          <tr>
            {columns.map((column) => (
              <th key={column.key} className={column.className}>
                {column.label}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.map((row) => (
            <tr key={rowKey(row)}>
              {columns.map((column) => (
                <td
                  key={column.key}
                  data-label={column.label}
                  className={column.className}
                >
                  {column.cell(row)}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
