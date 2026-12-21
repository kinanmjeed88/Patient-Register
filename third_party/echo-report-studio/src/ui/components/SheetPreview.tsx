import type { EchoReport } from '@/core/report';
import type { ClinicProfile } from '@/core/clinic';
import { TEMPLATE_WIDTH } from '@/core/template/geometry';
import { templateHotspots } from '@/core/template/hotspots';
import { SheetCanvas } from '@/ui/components/EditableSheet';
import type { BoxHeights } from '@/ui/components/EditableSheet';

export interface SheetPreviewProps {
  readonly report: EchoReport;
  readonly boxHeights: BoxHeights;
  readonly clinic?: ClinicProfile;
}

/**
 * The printed page as a plain image: no inputs, no handles, no hints.
 *
 * This is the default reading view — the clinician sees exactly what will be
 * exported and opts into editing (page or form) from the action bar.
 */
export function SheetPreview({ report, boxHeights, clinic }: SheetPreviewProps): JSX.Element {
  const { pageHeight } = templateHotspots({ boxHeights });
  return (
    <div
      className="sheet sheet-readonly"
      data-testid="sheet-image"
      // The page is one A4 sheet, always (see `pageHeight`).
      data-page-size="a4"
      style={{ aspectRatio: `${TEMPLATE_WIDTH} / ${pageHeight}` }}
    >
      <SheetCanvas report={report} boxHeights={boxHeights} clinic={clinic} />
    </div>
  );
}
