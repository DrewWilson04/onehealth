import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { legalHTML } from '../legal';

describe('legal pages', () => {
  it.each(['privacy-policy', 'terms-of-service'])('%s has no unfilled placeholders and valid lists', (name) => {
    const html = legalHTML(readFileSync(`../docs/legal/${name}.md`, 'utf8'));
    expect(html).not.toContain('{{');
    expect(html).not.toContain('**');
    expect(html).not.toContain('](');
    expect(html.split('<ul>').length).toBe(html.split('</ul>').length);
    expect(html).toContain('<h1>PulseBoard');
  });
});
