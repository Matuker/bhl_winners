import type { ButtonHTMLAttributes, ReactNode } from 'react';
import type { LucideIcon } from 'lucide-react';
import { Icon } from './Icon';

export type ButtonVariant = 'primary' | 'secondary' | 'danger';

const VARIANT: Record<ButtonVariant, string> = {
  primary: 'bg-primary text-primary-text border-primary hover:opacity-90',
  secondary: 'bg-transparent text-text border-line hover:bg-surface-2',
  danger: 'bg-transparent text-critical border-critical/60 hover:bg-critical/10',
};

type Props = ButtonHTMLAttributes<HTMLButtonElement> & {
  variant?: ButtonVariant;
  size?: 'sm' | 'md';
  icon?: LucideIcon;
  children?: ReactNode;
};

export function Button({ variant = 'secondary', size = 'md', icon, children, className = '', type = 'button', ...rest }: Props) {
  const sz = size === 'sm' ? 'h-7 px-2.5 text-[13px] gap-1.5' : 'h-9 px-3.5 text-sm gap-2';
  return (
    <button
      type={type}
      {...rest}
      className={`inline-flex items-center justify-center rounded-md border font-medium whitespace-nowrap transition-colors duration-150 disabled:cursor-not-allowed disabled:opacity-40 ${sz} ${VARIANT[variant]} ${className}`}
    >
      {icon && <Icon icon={icon} size={size === 'sm' ? 14 : 16} />}
      {children}
    </button>
  );
}
