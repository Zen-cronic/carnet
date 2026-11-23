// The three revamp directions: tokens (light and dark), type, mascot and icon style.
// Semantic roles map one to one onto Theme.swift: desk, page, ink, muted, ruling, pen (correction),
// action, onAction, disabled, highlighter (the dictionary marker), onHighlighter.

export const directions = {
  A: {
    name: 'Grid pad',
    story: 'An orange grid notepad, an eraser and a blue ink stamp',
    font: { family: 'Archivo', css: 'Archivo:wdth,wght@62..125,100..900', settings: "'wdth' 125", wDisplay: 800, wTitle: 850 },
    radius: 4, buttonEdge: true,
    light: { desk: '#ECECEC', page: '#FFFFFF', ink: '#121212', muted: '#5C5C5C', ruling: '#E3E3E3', pen: '#D23F00', action: '#FF5A1F', onAction: '#121212', disabled: '#DEDEDE', marker: '#1F4FE0', onMarker: '#FFFFFF', mascotBody: '#FFFFFF' },
    dark: { desk: '#1A1A1A', page: '#262626', ink: '#F2F2F2', muted: '#A8A8A8', ruling: '#343434', pen: '#FF7A45', action: '#FF5A1F', onAction: '#121212', disabled: '#383838', marker: '#6E93FF', onMarker: '#121212', mascotBody: '#FFFFFF' },
    paper: 'grid', markerStyle: 'stamp', icon: 'square',
  },
  B: {
    name: 'Blue ink',
    story: 'French school blue ink on a Seyès page, with a lime highlighter',
    font: { family: 'Schibsted Grotesk', css: 'Schibsted+Grotesk:wght@400..900', settings: 'normal', wDisplay: 800, wTitle: 900 },
    radius: 10, buttonEdge: false,
    light: { desk: '#EFEFEF', page: '#FFFFFF', ink: '#0D0D0D', muted: '#5C5C5C', ruling: '#E2E2E2', pen: '#1A4BDB', action: '#1A4BDB', onAction: '#FFFFFF', disabled: '#DEDEDE', marker: '#CFF24A', onMarker: '#0D0D0D', mascotBody: '#1A4BDB' },
    dark: { desk: '#121212', page: '#1F1F1F', ink: '#F4F4F4', muted: '#A8A8A8', ruling: '#333333', pen: '#84A9FF', action: '#2F62F0', onAction: '#FFFFFF', disabled: '#383838', marker: '#CFF24A', onMarker: '#0D0D0D', mascotBody: '#2F62F0' },
    paper: 'seyes', markerStyle: 'swipe', icon: 'round',
  },
  C: {
    name: 'Green pen',
    story: 'The green correcting pen some French teachers use instead of red, with a sky-blue tab',
    font: { family: 'Fredoka', css: 'Fredoka:wdth,wght@75..125,300..700', settings: "'wdth' 100", wDisplay: 650, wTitle: 700 },
    radius: 16, buttonEdge: true,
    light: { desk: '#EEEEEE', page: '#FFFFFF', ink: '#111111', muted: '#5C5C5C', ruling: '#E4E4E4', pen: '#087F37', action: '#2ECC6A', onAction: '#111111', disabled: '#DEDEDE', marker: '#9CCBFF', onMarker: '#111111', mascotBody: '#FFFFFF' },
    dark: { desk: '#191919', page: '#252525', ink: '#F2F2F2', muted: '#A8A8A8', ruling: '#363636', pen: '#3BD47A', action: '#2ECC6A', onAction: '#111111', disabled: '#383838', marker: '#9CCBFF', onMarker: '#111111', mascotBody: '#FFFFFF' },
    paper: 'card', markerStyle: 'tab', icon: 'filled',
  },
};
