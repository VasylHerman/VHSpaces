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
            sidebar: [
                {
                    label: 'Getting started',
                    items: ['getting-started/installation', 'getting-started/first-steps'],
                },
                { label: 'Guides', items: [{ autogenerate: { directory: 'guides' } }] },
                { label: 'Reference', items: [{ autogenerate: { directory: 'reference' } }] },
                'troubleshooting',
            ],
        }),
    ],
});
