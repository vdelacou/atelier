export const ActionButton = ({ label, onPress }: { label: string; onPress: () => void }) => (
  <button type="button" className="rounded px-4" onClick={onPress}>
    {label}
  </button>
);
