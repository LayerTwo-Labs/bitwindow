import { Learn } from '@/components/learn';
import { articleGroups } from '@/lib/learn-groups';

export const title = 'Learn · BitWindow';

export default function Page() {
  return <Learn groups={articleGroups} />;
}
