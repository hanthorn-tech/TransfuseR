import { openDemo } from '@/lib/demo';

/** The notice shown on the sign-in page and the home screen of the demo: this is a proof of concept and nothing in it is real. */
export default function DemoNotice() {
  return (
    <div className="demo-notice" role="note">
      <strong>Proof-of-concept demonstration</strong>
      <p>
        This is a <b>proof-of-concept demo</b>. <b>All data in it is fictional</b> and computer-generated: no real patients, EMS agencies, hospitals,
        blood suppliers or events are represented, and any resemblance to real ones is coincidental. Real Georgia place names and ZIP codes appear
        only so the maps can be drawn.
      </p>
      <p>
        Do not enter real patient or personal information. This demo is not for clinical, operational or regulatory use.
      </p>
      {openDemo() && <p><b>Everyone shares this demo.</b> It goes back to its original data each time someone signs out.</p>}
    </div>
  );
}
