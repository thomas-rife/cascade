//
//  CastCrewTests.swift
//  cascade-Tests
//
//  Tests for cast/crew classification and studio metadata.
//

import XCTest
import JellyfinAPI

final class CastCrewTests: XCTestCase {
    // MARK: - Helpers

    private func person(
        id: String? = nil,
        name: String? = nil,
        role: String? = nil,
        type: PersonKind? = nil,
        primaryImageTag: String? = nil
    ) -> BaseItemPerson {
        BaseItemPerson(
            id: id,
            name: name,
            primaryImageTag: primaryImageTag,
            role: role,
            type: type
        )
    }

    // MARK: - Cast classification

    func testActorsAndGuestStarsAreCast() {
        let crew = CastCrew(people: [
            person(id: "p1", name: "Actor One", role: "Actor", type: .actor),
            person(id: "p2", name: "Guest Star", role: "Guest Star", type: .guestStar),
        ])

        XCTAssertEqual(crew.cast.map(\.name), ["Actor One", "Guest Star"])
        XCTAssertTrue(crew.crew.isEmpty)
    }

    func testProductionRolesAreCrew() {
        let crew = CastCrew(people: [
            person(id: "p1", name: "Director One", role: "Director", type: .director),
            person(id: "p2", name: "Writer One", role: "Writer", type: .writer),
            person(id: "p3", name: "Producer One", role: "Producer", type: .producer),
            person(id: "p4", name: "Composer One", role: "Composer", type: .composer),
        ])

        XCTAssertTrue(crew.cast.isEmpty)
        XCTAssertEqual(crew.crew.map(\.name), ["Director One", "Writer One", "Producer One", "Composer One"])
    }

    func testServerOrderingIsPreserved() {
        let crew = CastCrew(people: [
            person(id: "p1", name: "First", role: "Actor", type: .actor),
            person(id: "p2", name: "Second", role: "Actor", type: .actor),
            person(id: "p3", name: "Third", role: "Actor", type: .actor),
        ])

        XCTAssertEqual(crew.cast.map(\.name), ["First", "Second", "Third"])
    }

    func testPeopleWithMultipleRolesKeepEveryCredit() {
        let crew = CastCrew(people: [
            person(id: "p1", name: "Multi-Role", role: "Director", type: .director),
            person(id: "p1", name: "Multi-Role", role: "Writer", type: .writer),
            person(id: "p1", name: "Multi-Role", role: "Actor", type: .actor),
        ])

        XCTAssertEqual(crew.cast.map(\.name), ["Multi-Role"])
        XCTAssertEqual(crew.crew.map(\.role), ["Director", "Writer"])
    }

    func testRoleAndTypeAreRetained() {
        let crew = CastCrew(people: [
            person(id: "p1", name: "Role Person", role: "Screenwriter", type: .writer, primaryImageTag: "tag-1"),
        ])

        let credit = crew.crew.first
        XCTAssertEqual(credit?.name, "Role Person")
        XCTAssertEqual(credit?.role, "Screenwriter")
        XCTAssertEqual(credit?.type, .writer)
        XCTAssertEqual(credit?.primaryImageTag, "tag-1")
    }

    // MARK: - Exclusions

    func testEntriesWithoutNamesAreExcluded() {
        let crew = CastCrew(people: [
            person(id: "p1", name: "  ", role: "Actor", type: .actor),
            person(id: "p2", name: nil, role: "Actor", type: .actor),
            person(id: "p3", name: "Kept", role: "Actor", type: .actor),
        ])

        XCTAssertEqual(crew.cast.map(\.name), ["Kept"])
    }

    func testUnclassifiedPeopleAreExcluded() {
        let crew = CastCrew(people: [
            person(id: "p1", name: "Unknown", role: "Some Role", type: .unknown),
            person(id: "p2", name: "No Type", role: "Some Role", type: nil),
            person(id: "p3", name: "Known", role: "Actor", type: .actor),
        ])

        XCTAssertEqual(crew.cast.map(\.name), ["Known"])
        XCTAssertTrue(crew.crew.isEmpty)
    }

    func testNilPeopleArrayProducesEmptyCredits() {
        let crew = CastCrew(people: nil)

        XCTAssertTrue(crew.cast.isEmpty)
        XCTAssertTrue(crew.crew.isEmpty)
    }

    func testCreditWithoutIdIsKept() {
        let crew = CastCrew(people: [
            person(id: nil, name: "No ID", role: "Actor", type: .actor, primaryImageTag: "tag"),
        ])

        XCTAssertEqual(crew.cast.first?.id, nil)
        XCTAssertEqual(crew.cast.first?.name, "No ID")
    }

    // MARK: - Studio metadata

    func testStudioNamesKeepServerOrderAndMultipleStudios() {
        let studios = [
            NameIDPair(id: "s1", name: "Studio One"),
            NameIDPair(id: "s2", name: "Studio Two"),
            NameIDPair(id: "s3", name: "Studio Three"),
        ]
        let item = BaseItemDto(id: "item-1", studios: studios)

        XCTAssertEqual(item.studioNames, ["Studio One", "Studio Two", "Studio Three"])
    }

    func testStudioNamesDropBlankEntries() {
        let studios = [
            NameIDPair(id: "s1", name: "  "),
            NameIDPair(id: "s2", name: "Studio Two"),
            NameIDPair(id: "s3", name: nil),
        ]
        let item = BaseItemDto(id: "item-1", studios: studios)

        XCTAssertEqual(item.studioNames, ["Studio Two"])
    }

    func testStudioNamesAreEmptyWhenAbsent() {
        let item = BaseItemDto(id: "item-1")

        XCTAssertEqual(item.studioNames, [])
    }

    func testStudioNamesAreEmptyWhenListIsNil() {
        let item = BaseItemDto(id: "item-1", studios: nil)

        XCTAssertEqual(item.studioNames, [])
    }

    // MARK: - Crew grouping

    private func crewCredit(_ name: String, role: String?, type: PersonKind? = .director) -> PersonCredit {
        PersonCredit(id: "p-\(name)", name: name, role: role, type: type, primaryImageTag: nil)
    }

    func testCrewGroupsByRole() {
        let crew = [
            crewCredit("Director One", role: "Director"),
            crewCredit("Director Two", role: "Director"),
            crewCredit("Writer One", role: "Writer", type: .writer),
            crewCredit("Producer One", role: "Producer", type: .producer),
        ]

        let groups = CastCrew.group(byRole: crew)

        XCTAssertEqual(groups.map(\.role), ["Director", "Writer", "Producer"])
        XCTAssertEqual(groups[0].names, ["Director One", "Director Two"])
        XCTAssertEqual(groups[1].names, ["Writer One"])
        XCTAssertEqual(groups[2].names, ["Producer One"])
    }

    func testCrewGroupsUsePrimaryRoleOrdering() {
        let crew = [
            crewCredit("Writer One", role: "Writer", type: .writer),
            crewCredit("Producer One", role: "Producer", type: .producer),
            crewCredit("Director One", role: "Director"),
            crewCredit("Exec One", role: "Executive Producer", type: .producer),
        ]

        let groups = CastCrew.group(byRole: crew)

        XCTAssertEqual(groups.map(\.role), ["Director", "Writer", "Producer", "Executive Producer"])
    }

    func testCrewGroupsPreserveMultipleRolesForSamePerson() {
        let crew = [
            crewCredit("Multi-Role", role: "Director", type: .director),
            crewCredit("Multi-Role", role: "Writer", type: .writer),
        ]

        let groups = CastCrew.group(byRole: crew)

        XCTAssertEqual(groups.map(\.role), ["Director", "Writer"])
        XCTAssertEqual(groups[0].names, ["Multi-Role"])
        XCTAssertEqual(groups[1].names, ["Multi-Role"])
    }

    func testCrewGroupsDeduplicateIdenticalNameAndRole() {
        let crew = [
            crewCredit("Repeat", role: "Director", type: .director),
            crewCredit("Repeat", role: "Director", type: .director),
            crewCredit("Repeat", role: "Writer", type: .writer),
        ]

        let groups = CastCrew.group(byRole: crew)

        XCTAssertEqual(groups.map(\.role), ["Director", "Writer"])
        XCTAssertEqual(groups[0].names, ["Repeat"])
        XCTAssertEqual(groups[1].names, ["Repeat"])
    }

    func testCrewGroupsUseTypeAsRoleFallback() {
        let crew = [
            crewCredit("No Role", role: nil, type: .writer),
        ]

        let groups = CastCrew.group(byRole: crew)

        XCTAssertEqual(groups.map(\.role), ["Writer"])
        XCTAssertEqual(groups[0].names, ["No Role"])
    }

    func testCrewGroupsPreserveServerOrderWithinGroups() {
        let crew = [
            crewCredit("Second", role: "Director", type: .director),
            crewCredit("First", role: "Director", type: .director),
            crewCredit("Third", role: "Director", type: .director),
        ]

        let groups = CastCrew.group(byRole: crew)

        XCTAssertEqual(groups[0].names, ["Second", "First", "Third"])
    }

    func testCrewGroupsKeepOtherRolesInFirstAppearanceOrder() {
        let crew = [
            crewCredit("Editor One", role: "Editor", type: .editor),
            crewCredit("Composer One", role: "Composer", type: .composer),
            crewCredit("Editor Two", role: "Editor", type: .editor),
        ]

        let groups = CastCrew.group(byRole: crew)

        XCTAssertEqual(groups.map(\.role), ["Editor", "Composer"])
        XCTAssertEqual(groups[0].names, ["Editor One", "Editor Two"])
    }

    func testCrewGroupsAreEmptyWhenNoCrew() {
        XCTAssertEqual(CastCrew.group(byRole: []), [])
    }

    // MARK: - Item convenience

    func testItemInitializerUsesItemPeople() {
        let item = BaseItemDto(
            id: "item-1",
            people: [
                person(id: "p1", name: "Actor", role: "Actor", type: .actor),
                person(id: "p2", name: "Director", role: "Director", type: .director),
            ]
        )

        let crew = CastCrew(item: item)

        XCTAssertEqual(crew.cast.map(\.name), ["Actor"])
        XCTAssertEqual(crew.crew.map(\.name), ["Director"])
    }
}
