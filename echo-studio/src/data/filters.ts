import type { FilterDefinition, ReferenceAlgorithm } from '@/core/types';

/**
 * Filter presets. Each preset is a curated *view* over the shared field
 * catalogue: it decides which parameters the worksheet offers and in which
 * order. The printed `Parameter Values` box is fixed by the doctor's paper and
 * is filled on the sheet itself, so the eight printed measurements are always
 * reachable whatever filter a report carries.
 *
 * Adding a filter never changes stored reports — reports persist the filter id
 * plus the captured values, so historic documents keep rendering exactly as
 * they were printed.
 */
export const FILTERS: readonly FilterDefinition[] = [
  {
    id: 'adult-general',
    nameEn: 'Adult general TTE',
    nameAr: 'فحص عام للبالغين',
    descriptionEn: 'Default complete transthoracic study: chambers, valves, Doppler and right heart.',
    descriptionAr: 'فحص الصدر الكامل الافتراضي: الحجرات والصمامات والدوبلر والقلب الأيمن.',
    fieldIds: [
      'lvef',
      'lvedd',
      'lvesd',
      'ivsd',
      'lwpwd',
      'lv-mass-index',
      'la-diameter',
      'la-volume-index',
      'ra-dimension',
      'rv-diameter',
      'tapse',
      'aortic-annulus',
      'aortic-root',
      'ascending-aorta',
      'aortic-stenosis',
      'aortic-regurgitation',
      'mitral-regurgitation',
      'tricuspid-regurgitation',
      'e-wave',
      'a-wave',
      'e-a-ratio',
      'e-prime-septal',
      'e-over-prime',
      'deceleration-time',
      'pasp',
      'rvsp',
      'ivc-diameter',
      'pericardial-effusion',
      'mapse',
    ],
  },
  {
    id: 'heart-failure',
    nameEn: 'Heart failure / systolic function',
    nameAr: 'قصور القلب ووظيفة الانقباض',
    descriptionEn: 'Focused on LV function, filling pressures and remodelling for HF follow-up.',
    descriptionAr: 'يركز على وظيفة البطين الأيسر وضغوط الامتلاء وإعادة التشكل لمتابعة قصور القلب.',
    fieldIds: [
      'lvef',
      'lvedd',
      'lvesd',
      'lv-mass-index',
      'la-volume-index',
      'e-wave',
      'a-wave',
      'e-a-ratio',
      'e-prime-septal',
      'e-over-prime',
      'deceleration-time',
      'tapse',
      'pasp',
      'ivc-diameter',
      'pericardial-effusion',
    ],
  },
  {
    id: 'valvular',
    nameEn: 'Valvular assessment',
    nameAr: 'تقييم الصمامات',
    descriptionEn: 'Aortic and mitral valve morphology, stenosis severity and regurgitation grading.',
    descriptionAr: 'تشريح الصمامين الأبهري والتاجي ودرجة التضيق والقلس.',
    fieldIds: [
      'lvef',
      'lvedd',
      'la-diameter',
      'aortic-annulus',
      'aortic-root',
      'ascending-aorta',
      'aortic-stenosis',
      'aortic-valve-area',
      'aortic-regurgitation',
      'mitral-regurgitation',
      'tricuspid-regurgitation',
      'pasp',
      'e-wave',
      'a-wave',
    ],
  },
  {
    id: 'pediatric',
    nameEn: 'Pediatric / congenital',
    nameAr: 'طب أطفال وعيوب خلقية',
    descriptionEn: 'Right-heart dominant view with TAPSE, RV dimensions and pulmonary pressures.',
    descriptionAr: 'منظر يركز على القلب الأيمن مع TAPSE وأبعاد البطين الأيمن وضغط الشريان الرئوي.',
    fieldIds: [
      'lvef',
      'lvedd',
      'la-diameter',
      'ra-dimension',
      'rv-diameter',
      'tapse',
      'pasp',
      'rvsp',
      'ivc-diameter',
      'aortic-annulus',
      'aortic-root',
      'mitral-regurgitation',
      'tricuspid-regurgitation',
      'aortic-regurgitation',
      'pericardial-effusion',
    ],
  },
  {
    id: 'post-op',
    nameEn: 'Post-operative follow-up',
    nameAr: 'متابعة ما بعد العملية',
    descriptionEn: 'Compact follow-up set: function, effusion and pulmonary pressure after surgery.',
    descriptionAr: 'مجموعة متابعة مختصرة: الوظيفة والانصباب وضغط الرئة بعد العملية.',
    fieldIds: [
      'lvef',
      'lvedd',
      'lvesd',
      'la-diameter',
      'tapse',
      'pasp',
      'pericardial-effusion',
      'aortic-regurgitation',
      'mitral-regurgitation',
      'tricuspid-regurgitation',
    ],
  },
  {
    id: 'constrained',
    nameEn: 'Restrictive / constrictive',
    nameAr: 'التقييد والانضغاط',
    descriptionEn: 'Diastolic physiology focus for restrictive and constrictive pericardial disease.',
    descriptionAr: 'تركيز على فسيولوجيا الانبساط في أمراض التامور التقييدية والانضغاطية.',
    fieldIds: [
      'lvef',
      'la-volume-index',
      'ra-dimension',
      'e-wave',
      'a-wave',
      'e-a-ratio',
      'e-prime-septal',
      'e-over-prime',
      'deceleration-time',
      'tapse',
      'ivc-diameter',
      'pericardial-effusion',
      'pasp',
    ],
  },
] as const;

export const DEFAULT_FILTER_ID: ReferenceAlgorithm = 'adult-general';

const FILTER_INDEX: ReadonlyMap<string, FilterDefinition> = new Map(
  FILTERS.map((filter) => [filter.id, filter]),
);

export function filterById(id: string | null | undefined): FilterDefinition {
  const found = id ? FILTER_INDEX.get(id) : undefined;
  return found ?? FILTER_INDEX.get(DEFAULT_FILTER_ID)!;
}

export function isFilterId(value: unknown): value is ReferenceAlgorithm {
  return typeof value === 'string' && FILTER_INDEX.has(value);
}
