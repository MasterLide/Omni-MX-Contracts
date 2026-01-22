import { expect } from "chai";
import { network } from "hardhat";

const { ethers } = await network.connect();

describe("Counter", function () {
  it("Should balanceOf function", async function () {
    const counter = await ethers.deployContract("VirtualToken",[1000000000000000000n,"0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266"]);

    expect((await counter.balanceOf("0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266")).toLocaleString).to.equal(BigInt(1000000000000000000n).toLocaleString);
  });

  it("Should transfer function", async function () {
    const counter = await ethers.deployContract("VirtualToken",[1000000000000000000n,"0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266"]);

    const deploymentBlockNumber = await ethers.provider.getBlockNumber();

    await counter.transfer("0x70997970c51812dc3a010c7d01b50e0d17dc79c8",123456789n);

    let total = BigInt(123456789n).toString();
    let total2 = BigInt(1000000000000000000n - 123456789n).toString();

    expect((await counter.balanceOf("0x70997970c51812dc3a010c7d01b50e0d17dc79c8")).toString()).to.equal(total);
    expect((await counter.balanceOf("0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266")).toString()).to.equal(total2);
  });
});
