import { useMutation } from "@tanstack/react-query";
import { useEffect, useRef, useState } from "react";
import { Loader2, Smartphone, Wallet } from "lucide-react";
import { toast } from "sonner";

import { Button } from "@/components/ui/button";
import {
  AlertDialog,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from "@/components/ui/alert-dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  Sheet,
  SheetContent,
  SheetDescription,
  SheetHeader,
  SheetTitle,
} from "@/components/ui/sheet";
import { Textarea } from "@/components/ui/textarea";
import { formatMoney, todayISO } from "@/lib/format";
import { debtService, type PaymentMethod } from "@/services/debt.service";

type SavedBalanceHandler = () => Promise<number>;

type RecordRepaymentSheetProps = {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  customerId: string;
  customerName: string;
  balance: number;
  currency: string;
  onSaved: SavedBalanceHandler;
};

export function RecordRepaymentSheet({
  open,
  onOpenChange,
  customerId,
  customerName,
  balance,
  currency,
  onSaved,
}: RecordRepaymentSheetProps) {
  const [amount, setAmount] = useState("");
  const [method, setMethod] = useState<PaymentMethod>("cash");
  const [reference, setReference] = useState("");
  const [idempotencyKey, setIdempotencyKey] = useState("");
  const balanceAtOpen = useRef(balance);

  useEffect(() => {
    balanceAtOpen.current = balance;
  }, [balance]);

  useEffect(() => {
    if (!open) return;
    setAmount(String(Number(balanceAtOpen.current.toFixed(2))));
    setMethod("cash");
    setReference("");
    setIdempotencyKey(globalThis.crypto.randomUUID());
  }, [open, customerId]);

  const savePayment = useMutation({
    mutationFn: () =>
      debtService.recordCustomerPayment({
        customerId,
        amount: Number(amount),
        method,
        reference: reference.trim(),
        idempotencyKey,
      }),
    onSuccess: async () => {
      const newBalance = await onSaved();
      toast.success("Repayment saved", {
        description: `New balance: ${formatMoney(newBalance, currency)}`,
      });
      onOpenChange(false);
    },
    onError: (error) =>
      toast.error(error instanceof Error ? error.message : "Could not save this repayment"),
  });

  const parsedAmount = Number(amount);
  const invalidAmount = !Number.isFinite(parsedAmount) || parsedAmount <= 0;
  const extra = Number.isFinite(parsedAmount) ? Math.max(0, parsedAmount - balance) : 0;

  return (
    <Sheet open={open} onOpenChange={onOpenChange}>
      <SheetContent side="right" className="flex w-full flex-col gap-0 p-0 sm:max-w-md">
        <SheetHeader className="border-b border-border px-4 py-4 sm:px-6">
          <SheetTitle>Record repayment</SheetTitle>
          <SheetDescription>
            Payment from {customerName}. Owes you {formatMoney(balance, currency)}.
          </SheetDescription>
        </SheetHeader>
        <div className="flex-1 space-y-5 overflow-y-auto px-4 py-5 sm:px-6">
          <div className="space-y-2">
            <Label htmlFor="repayment-amount">Amount received ({currency})</Label>
            <Input
              id="repayment-amount"
              inputMode="decimal"
              value={amount}
              onChange={(event) => setAmount(event.target.value)}
              className="h-12"
              aria-invalid={invalidAmount}
              autoFocus
            />
            {invalidAmount && (
              <p role="alert" className="text-xs text-destructive">
                Enter an amount greater than zero.
              </p>
            )}
            {extra > 0 && (
              <p className="text-xs text-muted-foreground">
                The extra {formatMoney(extra, currency)} will stay as credit on account.
              </p>
            )}
          </div>

          <div className="space-y-2">
            <Label>How did they pay?</Label>
            <div className="grid grid-cols-2 gap-2">
              <Button
                type="button"
                variant={method === "cash" ? "default" : "outline"}
                className="h-11"
                aria-pressed={method === "cash"}
                onClick={() => setMethod("cash")}
              >
                <Wallet className="size-4" /> Cash
              </Button>
              <Button
                type="button"
                variant={method === "mpesa" ? "default" : "outline"}
                className="h-11"
                aria-pressed={method === "mpesa"}
                onClick={() => setMethod("mpesa")}
              >
                <Smartphone className="size-4" /> M-Pesa
              </Button>
            </div>
          </div>

          {method === "mpesa" && (
            <div className="space-y-2">
              <Label htmlFor="repayment-reference">M-Pesa code (optional)</Label>
              <Input
                id="repayment-reference"
                value={reference}
                onChange={(event) => setReference(event.target.value)}
                placeholder="e.g. QAB12CD34"
                className="h-11 uppercase"
                autoCapitalize="characters"
              />
            </div>
          )}
        </div>
        <div className="border-t border-border bg-card px-4 py-4 sm:px-6">
          <Button
            type="button"
            size="lg"
            className="h-12 w-full"
            disabled={invalidAmount || !idempotencyKey || savePayment.isPending}
            onClick={() => savePayment.mutate()}
          >
            {savePayment.isPending && <Loader2 className="size-4 animate-spin" />}
            Save repayment
          </Button>
        </div>
      </SheetContent>
    </Sheet>
  );
}

type AddOldDebtSheetProps = {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  customerId: string;
  customerName: string;
  currency: string;
  onSaved: SavedBalanceHandler;
};

export function AddOldDebtSheet({
  open,
  onOpenChange,
  customerId,
  customerName,
  currency,
  onSaved,
}: AddOldDebtSheetProps) {
  const [amount, setAmount] = useState("");
  const [balanceDate, setBalanceDate] = useState(todayISO());
  const [note, setNote] = useState("");
  const [idempotencyKey, setIdempotencyKey] = useState("");

  useEffect(() => {
    if (!open) return;
    setAmount("");
    setBalanceDate(todayISO());
    setNote("");
    setIdempotencyKey(globalThis.crypto.randomUUID());
  }, [open, customerId]);

  const saveBalance = useMutation({
    mutationFn: () =>
      debtService.recordOpeningBalance({
        customerId,
        amount: Number(amount),
        balanceDate,
        note: note.trim(),
        idempotencyKey,
      }),
    onSuccess: async () => {
      const newBalance = await onSaved();
      toast.success("Old debt added", {
        description: `New balance: ${formatMoney(newBalance, currency)}`,
      });
      onOpenChange(false);
    },
    onError: (error) =>
      toast.error(error instanceof Error ? error.message : "Could not add this old debt"),
  });

  const parsedAmount = Number(amount);
  const invalidAmount = !Number.isFinite(parsedAmount) || parsedAmount <= 0;

  return (
    <Sheet open={open} onOpenChange={onOpenChange}>
      <SheetContent side="right" className="flex w-full flex-col gap-0 p-0 sm:max-w-md">
        <SheetHeader className="border-b border-border px-4 py-4 sm:px-6">
          <SheetTitle>Add old debt</SheetTitle>
          <SheetDescription>Record what {customerName} already owed from your notebook.</SheetDescription>
        </SheetHeader>
        <div className="flex-1 space-y-5 overflow-y-auto px-4 py-5 sm:px-6">
          <div className="space-y-2">
            <Label htmlFor="old-debt-amount">Amount owed ({currency})</Label>
            <Input
              id="old-debt-amount"
              inputMode="decimal"
              value={amount}
              onChange={(event) => setAmount(event.target.value)}
              className="h-12"
              aria-invalid={invalidAmount}
            />
            {invalidAmount && amount.length > 0 && (
              <p role="alert" className="text-xs text-destructive">
                Enter an amount greater than zero.
              </p>
            )}
          </div>
          <div className="space-y-2">
            <Label htmlFor="old-debt-date">Date the debt started</Label>
            <Input
              id="old-debt-date"
              type="date"
              value={balanceDate}
              onChange={(event) => setBalanceDate(event.target.value)}
              className="h-11"
            />
          </div>
          <div className="space-y-2">
            <Label htmlFor="old-debt-note">Note (optional)</Label>
            <Textarea
              id="old-debt-note"
              value={note}
              onChange={(event) => setNote(event.target.value)}
              placeholder="What was it for?"
              className="min-h-20"
            />
          </div>
        </div>
        <div className="border-t border-border bg-card px-4 py-4 sm:px-6">
          <Button
            type="button"
            size="lg"
            className="h-12 w-full"
            disabled={invalidAmount || !balanceDate || !idempotencyKey || saveBalance.isPending}
            onClick={() => saveBalance.mutate()}
          >
            {saveBalance.isPending && <Loader2 className="size-4 animate-spin" />}
            Save old debt
          </Button>
        </div>
      </SheetContent>
    </Sheet>
  );
}

export type VoidLedgerEntry = {
  id: string;
  kind: "payment" | "opening_balance";
  amount: number;
};

type VoidEntryDialogProps = {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  entry: VoidLedgerEntry | null;
  customerName: string;
  currency: string;
  onSaved: SavedBalanceHandler;
};

export function VoidEntryDialog({
  open,
  onOpenChange,
  entry,
  customerName,
  currency,
  onSaved,
}: VoidEntryDialogProps) {
  const [reason, setReason] = useState("");

  useEffect(() => {
    if (open) setReason("");
  }, [open, entry?.id]);

  const voidEntry = useMutation({
    mutationFn: () => {
      if (!entry) throw new Error("Choose an entry to undo");
      return entry.kind === "payment"
        ? debtService.voidCustomerPayment(entry.id, reason.trim())
        : debtService.voidOpeningBalance(entry.id, reason.trim());
    },
    onSuccess: async () => {
      const newBalance = await onSaved();
      toast.success("Entry marked as voided", {
        description: `New balance: ${formatMoney(newBalance, currency)}`,
      });
      onOpenChange(false);
    },
    onError: (error) =>
      toast.error(error instanceof Error ? error.message : "Could not undo this entry"),
  });

  const entryLabel = entry?.kind === "payment" ? "repayment" : "old debt";

  return (
    <AlertDialog open={open} onOpenChange={onOpenChange}>
      <AlertDialogContent className="max-w-md">
        <AlertDialogHeader>
          <AlertDialogTitle>Undo this {entryLabel}?</AlertDialogTitle>
          <AlertDialogDescription>
            It will stay in {customerName}’s history as voided and their balance will be updated.
            {entry ? ` Amount: ${formatMoney(entry.amount, currency)}.` : ""}
          </AlertDialogDescription>
        </AlertDialogHeader>
        <div className="space-y-2">
          <Label htmlFor="void-reason">Reason</Label>
          <Textarea
            id="void-reason"
            value={reason}
            onChange={(event) => setReason(event.target.value)}
            placeholder="Why are you undoing this entry?"
            className="min-h-20"
          />
        </div>
        <AlertDialogFooter>
          <AlertDialogCancel disabled={voidEntry.isPending}>Keep entry</AlertDialogCancel>
          <Button
            type="button"
            variant="destructive"
            disabled={!entry || !reason.trim() || voidEntry.isPending}
            onClick={() => voidEntry.mutate()}
          >
            {voidEntry.isPending && <Loader2 className="size-4 animate-spin" />}
            Confirm undo
          </Button>
        </AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
  );
}