import { docsLoader, i18nLoader } from '@astrojs/starlight/loaders';
import { docsSchema, i18nSchema } from '@astrojs/starlight/schema';
import { defineCollection } from 'astro:content';

export const collections = {
    docs: defineCollection({ loader: docsLoader(), schema: docsSchema() }),
    // Overrides of Starlight's own interface text; it ships English and Ukrainian already, so
    // this stays empty. Defining it keeps the build from warning that it is missing.
    i18n: defineCollection({ loader: i18nLoader(), schema: i18nSchema() }),
};
