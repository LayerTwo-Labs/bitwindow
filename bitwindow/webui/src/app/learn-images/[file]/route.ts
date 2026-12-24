import { articleImageFiles, readArticleImage } from '@/lib/learn-files';

export const dynamic = 'force-static';
export const dynamicParams = false;

export function generateStaticParams() {
  return articleImageFiles().map((file) => ({ file }));
}

export async function GET(_req: Request, { params }: { params: Promise<{ file: string }> }) {
  const { file } = await params;
  return new Response(new Uint8Array(readArticleImage(file)), { headers: { 'Content-Type': 'image/png' } });
}
