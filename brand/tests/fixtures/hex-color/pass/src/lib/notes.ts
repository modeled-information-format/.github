// Issue references and private members in a script: see #123.
/* fixes #142; #fade is an element id, and '#333' here is commented out */
export class Flag { #abc = 1; }
export const note = 'Fixed in #123';
/*
 * A block comment that runs over lines: was #34d3e8.
 */
export const mask = 'url(#fade)';
