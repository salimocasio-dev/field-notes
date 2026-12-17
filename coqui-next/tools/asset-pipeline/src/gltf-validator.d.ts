declare module "gltf-validator" {
  export interface ValidationReport {
    issues: {
      numErrors: number;
      numWarnings: number;
      messages: { severity: number; code: string; message: string; pointer?: string; offset?: number }[];
    };
  }

  export function validateBytes(
    bytes: Uint8Array,
    options: {
      format: "glb";
      maxIssues: number;
      writeTimestamp: boolean;
      externalResourceFunction: (uri: string) => Promise<Uint8Array>;
    },
  ): Promise<ValidationReport>;
}
