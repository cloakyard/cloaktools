/** Group trusted, build-time Markdown headings into Air reading sections. */
export function readingSections(html: string): string {
  return html.split(/(?=<h2\b)/).map(part => {
    const heading = part.match(/^<h2\b[^>]*\bid="([^"]+)"/);
    const label = heading ? `aria-labelledby="${heading[1]}"` : 'aria-label="Code example"';
    const content = part.replace(/<pre\b([^>]*)>/g, (_, attributes: string) => {
      const focus = /\stabindex\s*=/.test(attributes) ? '' : ' tabindex="0"';
      return `<pre${attributes}${focus} role="group" ${label}>`;
    });
    if (!heading) return content;
    return `<section aria-labelledby="${heading[1]}">${content.replace(/^<h2\b/, '<h2 tabindex="-1"')}</section>`;
  }).join('');
}
