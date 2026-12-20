import type { EchoReport, PatientInfo } from '@/core/report';

export interface PatientRegisterPatientContext {
  patientId: string;
  patient: Pick<PatientInfo, 'name' | 'age' | 'studyDate' | 'fileNumber'>;
}

interface NativeBridge {
  callHandler(handlerName: string, ...args: unknown[]): Promise<unknown>;
}

interface PatientRegisterWindow extends Window {
  flutter_inappwebview?: NativeBridge;
}

/** Send the complete, locally stored Echo report to the Flutter host, if embedded. */
export async function sendReportToPatientRegister(
  handlerName: 'echoReportFound' | 'echoReportSaved',
  report: EchoReport,
): Promise<void> {
  const bridge = (window as PatientRegisterWindow).flutter_inappwebview;
  if (!bridge) return;
  try {
    await bridge.callHandler(handlerName, report);
  } catch {
    // The standalone Echo Studio remains usable when no Patient Register host exists.
  }
}

export function normaliseBridgePatientName(value: string): string {
  return value
    .replace(/[\u064B-\u065F\u0670\u06D6-\u06ED]/g, '')
    .replace(/[\u0640]/g, '')
    .replace(/[أإآ]/g, 'ا')
    .replace(/ى/g, 'ي')
    .replace(/ة/g, 'ه')
    .replace(/\s+/g, ' ')
    .trim()
    .toLowerCase();
}
