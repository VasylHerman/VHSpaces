// @ts-check
import starlight from '@astrojs/starlight';
import { defineConfig } from 'astro/config';

// Published to GitHub Pages as a project site: https://vasylherman.github.io/VHSpaces/
export default defineConfig({
    site: 'https://vasylherman.github.io',
    base: '/VHSpaces',
    integrations: [
        starlight({
            title: 'VHSpaces',
            description: 'An i3-style tiling window manager for macOS.',
            social: [
                { icon: 'github', label: 'GitHub', href: 'https://github.com/VasylHerman/VHSpaces' },
            ],
            editLink: {
                baseUrl: 'https://github.com/VasylHerman/VHSpaces/edit/main/docs/',
            },
            lastUpdated: true,
            // src/pages/404.astro: one page in both languages
            disable404Route: true,
            // English at the root (/VHSpaces/...), Ukrainian under /VHSpaces/uk/...
            defaultLocale: 'root',
            locales: {
                root: { label: 'English', lang: 'en' },
                uk: { label: 'Українська', lang: 'uk' },
            },
            sidebar: [
                {
                    label: 'Getting started',
                    translations: { uk: 'Початок роботи' },
                    items: [{ autogenerate: { directory: 'getting-started' } }],
                },
                {
                    label: 'Guides',
                    translations: { uk: 'Посібники' },
                    items: [{ autogenerate: { directory: 'guides' } }],
                },
                {
                    label: 'Reference',
                    translations: { uk: 'Довідник' },
                    items: [{ autogenerate: { directory: 'reference' } }],
                },
                'privacy',
                'troubleshooting',
            ],
        }),
    ],
});
