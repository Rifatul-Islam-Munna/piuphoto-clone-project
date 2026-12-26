import { render, screen, fireEvent } from "@testing-library/react";
import { MemoryRouter } from "react-router-dom";
import { describe, expect, it, vi } from "vitest";
import AdminEventCard from "./AdminEventCard";
const event={_id:"demo",title:"Event",createdAt:"2026-12-12",isActive:true,isPublished:false,userId:{name:"Owner"}};
describe("admin event actions",()=>{
  it("opens the selected event and its cache workspace, with explicit status and delete actions",()=>{
    const onActive=vi.fn(),onPublish=vi.fn(),onDelete=vi.fn();
    render(<MemoryRouter><AdminEventCard event={event} onActive={onActive} onPublish={onPublish} onDelete={onDelete}/></MemoryRouter>);
    expect(screen.getByRole("link",{name:"Event details"})).toHaveAttribute("href","/admin/events/demo");
    expect(screen.getByRole("link",{name:"Image cache"})).toHaveAttribute("href","/admin/events/demo?section=cache");
    fireEvent.click(screen.getByRole("button",{name:"Deactivate"}));
    fireEvent.click(screen.getByRole("button",{name:"Publish"}));
    fireEvent.click(screen.getByRole("button",{name:"Delete"}));
    expect(onActive).toHaveBeenCalledOnce();expect(onPublish).toHaveBeenCalledOnce();expect(onDelete).toHaveBeenCalledOnce();
  });
});
