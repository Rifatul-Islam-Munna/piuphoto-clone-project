export const EDITOR_AI_TOOLS = {
  skin: 'Retouch visible skin subtly: reduce temporary blemishes and uneven tone while preserving natural pores, skin color, face identity and texture. Do not reshape features.',
  facial: 'Apply subtle natural facial portrait retouching. Preserve identity, facial proportions, expression, age, skin texture and original lighting; reduce distracting blemishes and under-eye shadows.',
  body: 'Apply gentle portrait retouching to clothing wrinkles and distracting minor details. Preserve the person’s identity, anatomy, body proportions and background; do not change age or weight.',
  group: 'Improve the group portrait using the second image only as a reference for the same people and their natural expressions. Correct closed eyes or awkward expressions if possible; preserve the first photo composition, all identities and number of people. Never add or remove people.',
} as const;
export type EditorAiTool = keyof typeof EDITOR_AI_TOOLS;
export function editorAiPrompt(tool: string, strength: number): string {
  if (!Object.prototype.hasOwnProperty.call(EDITOR_AI_TOOLS, tool)) throw new Error('Unsupported AI editing tool');
  if (!Number.isInteger(strength) || strength < 1 || strength > 100) throw new Error('Invalid AI strength');
  return EDITOR_AI_TOOLS[tool as EditorAiTool] + ' Retouch intensity: ' + strength + ' out of 100. Preserve the original framing, colors and details outside the requested area. Return one photorealistic photo.';
}
