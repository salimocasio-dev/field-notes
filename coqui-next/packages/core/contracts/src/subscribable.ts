/** Dart `Stream<T>`: `subscribe` returns the function that ends the subscription. */
export interface Subscribable<T> {
  subscribe(listener: (value: T) => void): () => void;
}
