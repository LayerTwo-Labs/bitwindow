import { LoginForm } from '@/components/login-form';

export const title = 'Sign in · BitWindow';

export default function LoginPage() {
  return (
    <main className="flex min-h-screen items-center justify-center bg-canvas p-3">
      <LoginForm />
    </main>
  );
}
