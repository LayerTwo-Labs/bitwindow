import Link from '@/lib/link';

export default function NotFound() {
  return (
    <main className="flex min-h-screen flex-col items-center justify-center gap-3 bg-canvas text-[14px]">
      <h1 className="text-[16px] font-semibold">Page not found</h1>
      <Link href="/" className="text-ink-2 underline">
        Go to the overview
      </Link>
    </main>
  );
}
