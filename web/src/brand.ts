/** Single place to rename the web app (mirror of APP_NAME in ios/Config/AppConfig.xcconfig). */
export const BRAND = {
  name: 'PulseBoard',
  tagline: 'Your Apple Health data, privately in your browser.',
  /**
   * Shown in the Terms and Privacy Policy. Public. Temporary until launch (see
   * docs/legal/before-launch.md); set supportEmail before publishing the site.
   */
  legalName: 'One Health',
  supportEmail: '',
  governingLaw: 'the State of Ohio',
} as const;
