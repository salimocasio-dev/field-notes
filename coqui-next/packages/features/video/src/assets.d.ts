declare module "*.css";
declare module "*.vtt?raw" {
  const content: string;
  export default content;
}
