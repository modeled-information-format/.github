// Private members and fragment selectors only look like hex colors.
export class Counter {
  #abc = 1;
  static #bad = 2;
  #add(): number {
    return this.#abc + Counter.#bad;
  }
  jump(): void {
    document.querySelector('#fab')?.scrollIntoView();
    if (location.hash === '#add') this.#add();
  }
}
export const nav = [{ label: 'Top', link: '#abc' }];
