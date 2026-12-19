import { defineConfig } from 'astro/config';
import starlight from '@astrojs/starlight';

export default defineConfig({
  site: 'https://docs.hammercontrol.com',
  integrations: [
    starlight({
      title: 'hammer-control',
      description:
        'Keep every Mac app current. Give root almost nothing. A signed catalog, a tiny root helper, swiftDialog deferrals and a Jamf-native status feed.',
      logo: {
        src: './src/assets/mark.svg',
        alt: 'hammer-control',
      },
      favicon: '/mark.svg',
      social: [
        {
          icon: 'github',
          label: 'GitHub',
          href: 'https://github.com/HelloWorld-PC/hammer-control-community',
        },
      ],
      editLink: {
        baseUrl: 'https://github.com/HelloWorld-PC/hammer-control-community/edit/main/docs/',
      },
      customCss: ['./src/styles/custom.css'],
      sidebar: [
        {
          label: 'Getting started',
          items: [
            { label: "Who it's for", slug: 'getting-started/who-its-for' },
            { label: 'Install', slug: 'getting-started/install' },
            { label: 'Quickstart', slug: 'getting-started/quickstart' },
            { label: 'Verify a release', slug: 'getting-started/verify' },
          ],
        },
        {
          label: 'Concepts',
          items: [
            { label: 'How it works', slug: 'concepts/how-it-works' },
            { label: 'Security model', slug: 'concepts/security-model' },
            { label: 'Data boundary', slug: 'concepts/data-boundary' },
            { label: 'Deferrals and policy', slug: 'concepts/policy' },
            { label: 'Rings and approvals', slug: 'concepts/rings' },
            { label: 'Catalog trust', slug: 'concepts/catalog-trust' },
          ],
        },
        {
          label: 'Guides',
          items: [
            { label: 'Jamf deployment', slug: 'guides/jamf' },
            { label: 'Jamf Now setup', slug: 'guides/jamf-now' },
            { label: 'Managed profile', slug: 'guides/profile' },
            { label: 'Connect to your organization', slug: 'guides/organization' },
            { label: 'Mac app', slug: 'guides/mac-app' },
            { label: 'Utilities', slug: 'guides/utilities' },
            { label: 'No-root mode', slug: 'guides/no-root' },
            { label: 'Catalog signing', slug: 'guides/signing' },
            { label: 'Post-quantum signatures', slug: 'guides/post-quantum' },
            { label: 'Private catalog', slug: 'guides/private-catalog' },
            { label: 'Catalog coverage', slug: 'guides/coverage' },
            { label: 'Installomator discovery', slug: 'guides/installomator' },
            { label: 'Release key ceremony', slug: 'guides/release-key' },
            { label: 'Catalog refresh', slug: 'guides/catalog-refresh' },
            { label: 'Local development', slug: 'guides/development' },
            { label: 'Pilot demo', slug: 'guides/pilot-demo' },
          ],
        },
        {
          label: 'Reference',
          items: [
            { label: 'CLI', slug: 'reference/cli' },
            { label: 'Catalog format', slug: 'reference/catalog-format' },
            { label: 'Status JSON', slug: 'reference/status-json' },
            { label: 'Versioning and releases', slug: 'reference/versioning' },
            { label: 'Reporting contract', slug: 'reference/reporting' },
            { label: 'Environment variables', slug: 'reference/environment' },
            { label: 'Architecture', slug: 'reference/architecture' },
          ],
        },
        {
          label: 'Help',
          items: [
            { label: 'FAQ', slug: 'faq' },
            { label: 'Troubleshooting', slug: 'troubleshooting' },
            { label: 'Contributing', link: 'https://github.com/HelloWorld-PC/hammer-control-community/blob/main/CONTRIBUTING.md' },
            { label: 'Security', link: 'https://github.com/HelloWorld-PC/hammer-control-community/blob/main/SECURITY.md' },
            { label: 'Changelog', link: 'https://github.com/HelloWorld-PC/hammer-control-community/blob/main/CHANGELOG.md' },
            { label: 'Releases', link: 'https://github.com/HelloWorld-PC/hammer-control-community/releases' },
          ],
        },
      ],
    }),
  ],
});
