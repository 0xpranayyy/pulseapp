import { svg } from "lit-html";

// One set, one weight.
const shapes = {
  home: svg`<path d="M4 11l8-7 8 7v8a1 1 0 0 1-1 1h-4v-6H9v6H5a1 1 0 0 1-1-1z"/>`,
  live: svg`<circle cx="12" cy="12" r="2"/><path d="M7.8 16.2a6 6 0 0 1 0-8.4M16.2 7.8a6 6 0 0 1 0 8.4M5 19a10 10 0 0 1 0-14M19 5a10 10 0 0 1 0 14"/>`,
  bag: svg`<rect x="3.5" y="8" width="17" height="11.5" rx="2.5"/><path d="M8.5 8V6.5a2 2 0 0 1 2-2h3a2 2 0 0 1 2 2V8M3.500 13h17"/>`,
  search: svg`<circle cx="11" cy="11" r="6.500"/><path d="M16 16l4.500 4.500"/>`,
  star: svg`<path d="M12 4l2.500 5.100 5.500.8-4 3.900 1 5.500-5-2.600-5 2.600 1-5.500-4-3.900 5.500-.8z"/>`,
  link: svg`<path d="M10 14a4 4 0 0 0 5.700 0l3-3a4 4 0 0 0-5.700-5.700l-1 1M14 10a4 4 0 0 0-5.700 0l-3 3a4 4 0 0 0 5.700 5.700l1-1"/>`,
  mail: svg`<rect x="3.500" y="5.500" width="17" height="13" rx="2.500"/><path d="M4.500 7.500l7.500 6 7.500-6"/>`,
  close: svg`<path d="M6 6l12 12M18 6L6 18"/>`,
};
export const icon = (name: keyof typeof shapes, size = 20) => svg`<svg class="ic" width=${size} height=${size} viewBox="0 0 24 24" aria-hidden="true">${shapes[name]}</svg>`;

let ids = 0;
/** The Pulse mark, cut wherever a price says. */
export const mark = (size: number, cut: number) => {
  const id = `mk${++ids}`;
  return svg`<svg class="mark" width=${size} height=${size} viewBox="0 0 100 100" aria-hidden="true"><clipPath id=${id}><circle cx="50" cy="50" r="50"/></clipPath><g clip-path="url(#${id})"><rect width=${Math.max(0, cut - 3)} height="100" fill="currentColor"/><rect x=${cut + 3} width="100" height="100" fill="var(--lilac)"/></g></svg>`;
};

export const google = svg`<svg width="20" height="20" viewBox="0 0 48 48" aria-hidden="true"><path fill="#4285F4" d="M45.100 24.500c0-1.600-.1-3.100-.4-4.500H24v8.500h11.800a10 10 0 0 1-4.400 6.600v5.500h7.100c4.200-3.800 6.600-9.500 6.600-16.100z"/><path fill="#34A853" d="M24 46c5.900 0 10.900-2 14.500-5.300l-7.100-5.500c-2 1.300-4.500 2.100-7.400 2.100-5.700 0-10.500-3.900-12.300-9H4.400v5.700A22 22 0 0 0 24 46z"/><path fill="#FBBC05" d="M11.700 28.200a13 13 0 0 1 0-8.400v-5.700H4.400a22 22 0 0 0 0 19.800z"/><path fill="#EA4335" d="M24 10.800c3.200 0 6.100 1.100 8.400 3.300l6.300-6.300A22 22 0 0 0 4.400 14.100l7.300 5.700c1.800-5.200 6.600-9 12.300-9z"/></svg>`;
export const apple = svg`<svg width="20" height="20" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M16.700 12.700c0-2.500 2-3.700 2.100-3.800-1.200-1.700-3-1.900-3.600-1.900-1.500-.2-3 .9-3.800.9s-2-.9-3.300-.9c-1.700 0-3.200 1-4.100 2.500-1.800 3-.5 7.500 1.200 10 .9 1.200 1.900 2.600 3.200 2.500 1.300-.1 1.800-.8 3.300-.8s2 .8 3.400.8c1.400 0 2.300-1.200 3.100-2.400 1-1.400 1.400-2.800 1.400-2.800-.1-.1-2.900-1.100-2.900-4.100zM14.300 5.400c.7-.8 1.100-2 1-3.100-1 0-2.200.7-2.900 1.500-.6.7-1.200 1.900-1 3 1.100.1 2.200-.6 2.900-1.400z"/></svg>`;
