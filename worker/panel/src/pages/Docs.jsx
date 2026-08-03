import { useMemo, useState } from 'react';
import { DOCS } from '../docs.js';
import { Empty, Field } from '../ui.jsx';

/** Every block type the notes use. Adding one means adding a case here. */
function Block({ block }) {
  if (block.h3) return <h3>{block.h3}</h3>;
  if (block.p) return <p>{block.p}</p>;
  if (block.pre) return <pre>{block.pre}</pre>;
  if (block.note) return <p className="note">{block.note}</p>;
  if (block.ul) {
    return (
      <ul>
        {block.ul.map((item, i) => (
          <li key={i}>{item}</li>
        ))}
      </ul>
    );
  }
  return null;
}

const textOf = (section) =>
  [
    section.title,
    ...section.blocks.flatMap((block) =>
      block.ul ? block.ul : [block.h3, block.p, block.pre, block.note],
    ),
  ]
    .filter(Boolean)
    .join(' ')
    .toLowerCase();

export default function Docs() {
  const [filter, setFilter] = useState('');

  // Searched whole, not per block: an answer is usually a section, and showing
  // one matching bullet out of its context is worse than showing the section.
  const sections = useMemo(() => {
    const needle = filter.trim().toLowerCase();
    if (!needle) return DOCS;
    return DOCS.filter((section) => textOf(section).includes(needle));
  }, [filter]);

  return (
    <div className="docs">
      <div className="card">
        <h2>دليل البناء والإصدار</h2>
        <p className="note">
          كل ما يلزم لبناء دفتر الحسابات وإصداره وتوزيعه، ولماذا هو هكذا. مصدره{' '}
          <code>panel/src/docs.js</code> — عدّله هناك وأعد النشر.
        </p>
        <Field
          label="بحث"
          placeholder="توقيع، نسخ احتياطي، Gradle…"
          value={filter}
          onChange={(e) => setFilter(e.target.value)}
        />
        <div className="row">
          {DOCS.map((section) => (
            <a key={section.id} href={`#${section.id}`}>
              {section.title}
            </a>
          ))}
        </div>
      </div>

      {sections.length === 0 && (
        <div className="card">
          <Empty>لا يوجد قسم مطابق.</Empty>
        </div>
      )}

      {sections.map((section) => (
        <div className="card" id={section.id} key={section.id}>
          <h2>{section.title}</h2>
          {section.blocks.map((block, i) => (
            <Block block={block} key={i} />
          ))}
        </div>
      ))}
    </div>
  );
}
