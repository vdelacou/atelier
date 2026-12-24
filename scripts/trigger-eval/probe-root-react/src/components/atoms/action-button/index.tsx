import type { FC } from 'react';

export type ActionButtonProps = { readonly label: string; readonly tone?: 'primary' | 'quiet'; readonly onPress: () => void };

export const ActionButton: FC<ActionButtonProps> = ({ label, tone = 'primary', onPress }) => (
  <button type="button" className={`button-${tone}`} onClick={onPress}>
    {label}
  </button>
);
