/** Lines of text, each after a dot. */
export function BulletLines({ lines }: { lines: string[] }) {
  return (
    <ul className="flex flex-col">
      {lines.map((line) => (
        <li key={line} className="flex items-start gap-2.5 py-1 text-[16px] leading-[1.25]">
          <span aria-hidden="true">{'•'}</span>
          <span className="line-clamp-3 min-w-0 flex-1 break-words">{line}</span>
        </li>
      ))}
    </ul>
  );
}
