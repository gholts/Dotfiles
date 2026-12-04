import { getFiber } from "../react";

interface CountUp {
    d?: Element;
    options?: { formattingFn?: (value: number) => unknown };
    printValue: (value: number) => void;
}

let counterWriterInstalled = false;

function wrapCounterWriter(
    original: CountUp["printValue"],
): CountUp["printValue"] {
    if (typeof original !== "function") return original;
    const source = String(original);
    if (!source.includes("formattingFn") || !source.includes("innerHTML"))
        return original;
    return function (this: CountUp, value: number) {
        const element = this.d;
        const format = this.options?.formattingFn;
        if (element?.tagName !== "SPAN" || typeof format !== "function") {
            return original.apply(this, [value]);
        }
        const output = format.call(this.options, value);
        if (typeof output !== "string" || /[<&\r\u0000]/.test(output)) {
            element.innerHTML = output as string;
            return;
        }
        const text = element.firstChild;
        if (text?.nodeType === 3 && !text.nextSibling) {
            if ((text as Text).data !== output) (text as Text).data = output;
        } else if (
            element.textContent !== output ||
            element.childElementCount
        ) {
            element.textContent = output;
        }
    };
}

function installCounterWriter(
    this: CountUp,
    original: CountUp["printValue"],
): void {
    Object.defineProperty(this, "printValue", {
        value: wrapCounterWriter(original),
        writable: true,
        configurable: true,
        enumerable: true,
    });
}

export function optimizeAnimatedNumbers(): void {
    if (counterWriterInstalled) return;
    const counters: CountUp[] = [];
    for (const element of document.querySelectorAll(
        'span[class*="ScAnimatedNumber-"]',
    )) {
        for (
            let node = getFiber(element);
            node;
            node = node.return ?? undefined
        ) {
            const counter = node.stateNode?.instance;
            if (
                counter?.d === element &&
                typeof counter.printValue === "function"
            ) {
                counters.push(counter);
                break;
            }
        }
    }
    if (!counters.length) return;
    counterWriterInstalled = true;
    const Counter = counters[0].constructor;
    if (typeof Counter !== "function" || !String(Counter).includes("[CountUp]"))
        return;
    const prototype = Counter.prototype;
    if (
        !prototype ||
        prototype === Object.prototype ||
        !Object.isExtensible(prototype) ||
        Object.getOwnPropertyDescriptor(prototype, "printValue")
    )
        return;
    Object.defineProperty(prototype, "printValue", {
        configurable: true,
        set: installCounterWriter,
    });
    for (const counter of counters) {
        if (
            counter.constructor === Counter &&
            Object.getOwnPropertyDescriptor(counter, "printValue")?.writable
        ) {
            counter.printValue = wrapCounterWriter(counter.printValue);
        }
    }
}
