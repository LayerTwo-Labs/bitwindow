/** The build of this app, as the About section shows it. */
export type AppBuild = { application: string; version: string; buildDate: string; commit: string };

const build: AppBuild = {
  application: process.env.NEXT_PUBLIC_APP_NAME ?? '',
  version: process.env.NEXT_PUBLIC_APP_VERSION ?? '',
  buildDate: process.env.NEXT_PUBLIC_BUILD_DATE ?? '',
  commit: process.env.NEXT_PUBLIC_COMMIT ?? '',
};

/** The build of this app. */
export function useAppBuild(): AppBuild {
  return build;
}
