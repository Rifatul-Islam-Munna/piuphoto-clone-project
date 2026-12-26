import { render, screen, fireEvent } from "@testing-library/react";
import { MemoryRouter } from "react-router-dom";
import { describe, expect, it, vi } from "vitest";
import EventProjectCard from "./EventProjectCard";

vi.mock("@/api-hooks/react-query-wrapper", () => ({ useQueryWrapper: () => ({ data: { data: [] } }) }));
const event = { _id: "event-123", title: "Wedding", isPublished: true, isActive: true, createdAt: "2026-12-20T00:00:00Z", photosCount: 24, inviteSummary: { acceptedInvites: 2 } };
function renderCard() {
  const callbacks = { onShare: vi.fn(), onCopy: vi.fn(), onDelete: vi.fn(), onTeam: vi.fn(), onEdit: vi.fn(), onToggleActive: vi.fn(), onTogglePublished: vi.fn() };
  render(<MemoryRouter><EventProjectCard event={event} {...callbacks} /></MemoryRouter>);
  return callbacks;
}
describe("Event project card", () => {
  it("shows actual photo count and event-specific page links", () => {
    renderCard();
    expect(screen.getByText("24 photos")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Event settings" })).toHaveAttribute("href", "/planner/event/event-123/experience");
    expect(screen.getByRole("link", { name: "Manage photos" })).toHaveAttribute("href", "/planner/gallery?eventId=event-123");
    expect(screen.getByRole("link", { name: "Retouch" })).toHaveAttribute("href", "/planner/retouch?eventId=event-123");
    expect(screen.getByRole("link", { name: "Review" })).toHaveAttribute("href", "/planner/retouch?eventId=event-123&mode=review");
    expect(screen.getByRole("link", { name: "Package" })).toHaveAttribute("href", "/planner/event/event-123/package");
  });
  it("dispatches modal and event actions without navigating", () => {
    const cb = renderCard();
    fireEvent.click(screen.getByRole("button", { name: "Share" }));
    fireEvent.click(screen.getByRole("button", { name: "Duplicate" }));
    fireEvent.click(screen.getByRole("button", { name: "Delete" }));
    expect(cb.onShare).toHaveBeenCalledOnce();
    expect(cb.onCopy).toHaveBeenCalledOnce();
    expect(cb.onDelete).toHaveBeenCalledOnce();
  });
});

describe("Photographer event cards", () => {
  it("keeps all management links in the photographer workspace for solo events", () => {
    const onShare = vi.fn();
    render(<MemoryRouter><EventProjectCard event={event} workspace="photographer" onShare={onShare} /></MemoryRouter>);
    expect(screen.getByRole("link", { name: "Event settings" })).toHaveAttribute("href", "/photographer/event/event-123/manage");
    expect(screen.getByRole("link", { name: "Manage photos" })).toHaveAttribute("href", "/photographer/gallery?eventId=event-123&scope=managed");
    expect(screen.getByRole("link", { name: "Review" })).toHaveAttribute("href", "/photographer/retouch?eventId=event-123&scope=managed&mode=review");
    expect(screen.getByRole("link", { name: "Package" })).toHaveAttribute("href", "/photographer/event/event-123/package");
    fireEvent.click(screen.getByRole("button", { name: "Share" }));
    expect(onShare).toHaveBeenCalledOnce();
  });
  it("does not expose event management or destructive actions for assigned photographers", () => {
    const onShare = vi.fn();
    render(<MemoryRouter><EventProjectCard event={event} workspace="photographer" assignedRole="photographer" onShare={onShare} /></MemoryRouter>);
    expect(screen.getByText("Assigned")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Manage photos" })).toHaveAttribute("href", "/photographer/gallery?eventId=event-123&scope=assigned");
    expect(screen.getByRole("link", { name: "Retouch" })).toHaveAttribute("href", "/photographer/retouch?eventId=event-123&scope=assigned");
    expect(screen.queryByRole("link", { name: "Event settings" })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Review" })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Package" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Delete" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Duplicate" })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Share" }));
    expect(onShare).toHaveBeenCalledOnce();
  });
});
