// @ts-check
import { defineConfig } from 'astro/config';
import starlight from '@astrojs/starlight';
import starlightScrollToTop from 'starlight-scroll-to-top'

import icon from 'astro-icon';

// https://astro.build/config
export default defineConfig({
    integrations: [starlight({
        components: {
            Footer: './src/components/Footer.astro',
        },
        plugins: [starlightScrollToTop({
            position: 'right',
            tooltipText: 'Back to Top',
            showTooltip: true,
            svgStrokeWidth: 2,
            svgPath: 'M12 17V7m-5 5 5-5 5 5',
            showProgressRing: true,
            borderRadius: '50',
            progressRingColor: 'rgba(255, 255, 255, 0.9)'
        })],
        title: 'Sitemarker',
        customCss: ['./src/styles/sitemarker.css',],
        social: [
            { icon: 'github', label: 'GitHub', href: 'https://github.com/aerocyber/sitemarker' },
            { icon: 'gitlab', label: 'GitLab', href: 'https://gitlab.com/aerocyber/sitemarker' },
        ],
        sidebar: [
            {
                label: 'Installation Guide',
                items: [
                    // Each item here is one entry in the navigation menu.
                    { label: 'Install on Android', slug: 'installation/android' },
                ],
            },
            {
                label: 'Reference',
                items: [{ autogenerate: { directory: 'reference' } }],
            },
        ],
    }), icon()],
});