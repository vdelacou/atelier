'use client';
import { useEffect, useState } from 'react';

export const OrdersPage = () => {
  const [references, setReferences] = useState<string[]>([]);
  useEffect(() => {
    void fetch('/api/orders').then(async (response) => setReferences(await response.json()));
  }, []);
  return <ul>{references.map((reference) => <li key={reference}>{reference}</li>)}</ul>;
};
